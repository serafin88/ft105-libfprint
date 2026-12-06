/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#define _POSIX_C_SOURCE 200809L

#include "ma_client.h"

#include <gio/gio.h>

#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <poll.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>

#define IPC_TIMEOUT_MS 15000
#define CONNECT_RETRY_MS 10
#define FT105_SOCKET_DIR "/run/ft105"
#define FT105_SYSTEM_SOCKET FT105_SOCKET_DIR "/worker.sock" 

struct MaClient
{
    GSubprocess *process;
    int fd;
    GCancellable *cancellable;
};

static gint64 now_ms(void)
{
    return g_get_monotonic_time() / 1000;
}

static gint64 deadline_ms(void)
{
    return now_ms() + IPC_TIMEOUT_MS;
}

static void invalidate_connection(MaClient *client)
{
    if (client->fd >= 0) {
        close(client->fd);
        client->fd = -1;
    }
}

/* Return socket events, zero on timeout, or -1 on cancellation/error.
 * An fd of -1 waits only for cancellation or the deadline. */
static int wait_for_io(
    int fd, short events, GCancellable *cancellable, gint64 deadline)
{
    GPollFD cancel_fd = {0};

    if (cancellable &&
        !g_cancellable_make_pollfd(cancellable, &cancel_fd))
        return -1;

    struct pollfd fds[] = {
        { .fd = fd, .events = events },
        { .fd = cancellable ? cancel_fd.fd : -1, .events = POLLIN }
    };
    int result;

    for (;;) {
        if (g_cancellable_is_cancelled(cancellable)) {
            result = -1;
            break;
        }

        gint64 remaining = deadline - now_ms();
        if (remaining <= 0) {
            result = 0;
            break;
        }

        int rc = poll(fds, G_N_ELEMENTS(fds), (int)remaining);
        if (rc < 0 && errno == EINTR)
            continue;

        if (rc < 0 || fds[1].revents || g_cancellable_is_cancelled(cancellable))
            result = -1;
        else
            result = now_ms() < deadline ? fds[0].revents : 0;
        break;
    }

    if (cancellable)
        g_cancellable_release_fd(cancellable);

    return result;
}

static int transfer(
    MaClient *client,
    void *buffer,
    size_t size,
    int writing,
    gint64 deadline)
{
    if (!client || client->fd < 0)
        return -1;

    uint8_t *data = buffer;

    while (size > 0) {
        int events = wait_for_io(
            client->fd, writing ? POLLOUT : POLLIN,
            client->cancellable, deadline);

        if (events <= 0 || (events & (POLLERR | POLLNVAL)))
            goto failed;

        ssize_t transferred;

        if (writing) {
            transferred = send(
                client->fd, data, size,
                MSG_NOSIGNAL | MSG_DONTWAIT);
        } else {
            transferred = recv(
                client->fd, data, size,
                MSG_DONTWAIT);
        }

        if (transferred < 0 &&
            (errno == EINTR ||
             errno == EAGAIN ||
             errno == EWOULDBLOCK))
            continue;

        if (transferred <= 0)
            goto failed;

        data += transferred;
        size -= (size_t)transferred;
    }

    return 0;

failed:
    invalidate_connection(client);
    if (g_cancellable_is_cancelled(client->cancellable))
        g_printerr("[client] IPC cancelled\n");
    else
        g_printerr("[client] IPC transfer failed\n");

    return -1;
}

static int send_data(
    MaClient *client,
    const void *data,
    size_t size,
    gint64 deadline)
{
    return transfer(
        client, (void *)data,
        size, 1, deadline);
}

static int receive_data(
    MaClient *client,
    void *data,
    size_t size,
    gint64 deadline)
{
    return transfer(
        client, data, size, 0, deadline);
}

static int receive_result(
    MaClient *client, uint8_t command,
    gint64 deadline)
{
    uint8_t reply[4];

    if (receive_data(
        client, reply, sizeof reply,
        deadline) != 0)
        return MA_ERROR;

    uint32_t value =
        (uint32_t)reply[0] |
        ((uint32_t)reply[1] << 8) |
        ((uint32_t)reply[2] << 16) |
        ((uint32_t)reply[3] << 24);

    if (value == 0)
        return MA_OK;
    if (value == UINT32_MAX && command != 'H' && command != 'Q')
        return MA_ERROR;
    if (value == 1 && (command == 'A' || command == 'V'))
        return 1;

    invalidate_connection(client);

    return MA_ERROR;
}

static int simple_command(
    MaClient *client,
    uint8_t command,
    gint64 deadline)
{
    if (send_data(
        client, &command, 1,
        deadline) != 0)
        return MA_ERROR;

    return receive_result(client, command, deadline);
}

/* Takes ownership of the connected fd and the optional child process. */
static MaClient *start_session(
    int fd, GSubprocess *process, GCancellable *cancellable, gint64 deadline)
{
    MaClient *client = g_new0(MaClient, 1);

    client->fd = fd;
    client->process = process;
    ma_client_set_cancellable(client, cancellable);

    if (simple_command(client, 'H', deadline) != MA_OK) {
        ma_client_close(client);
        return NULL;
    }

    return client;
}

static gboolean connect_socket(
    int fd, const struct sockaddr_un *address, socklen_t address_size,
    GCancellable *cancellable, gint64 deadline)
{
    while (now_ms() < deadline && !g_cancellable_is_cancelled(cancellable)) {
        if (connect(fd, (const struct sockaddr *)address, address_size) == 0)
            return TRUE;

        switch (errno) {
        case EISCONN:
            return TRUE;
        case EINTR:
            continue;
        case EAGAIN:
            /* Linux reports a full Unix listener backlog via EAGAIN.
             * The socket has no pending connection to poll in this case. */
            if (wait_for_io(-1, 0, cancellable,
                            MIN(deadline, now_ms() + CONNECT_RETRY_MS)) < 0)
                return FALSE;
            continue;
        case EINPROGRESS:
        case EALREADY: {
            int error;
            socklen_t size = sizeof error;

            if (wait_for_io(fd, POLLOUT, cancellable, deadline) <= 0)
                return FALSE;

            if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &size) < 0)
                return FALSE;

            return error == 0;
        }
        default:
            return FALSE;
        }
    }

    return FALSE;
}

static MaClient *connect_session(
    const char *socket_path,
    GCancellable *cancellable,
    gboolean trusted_root)
{
    struct sockaddr_un address = { .sun_family = AF_UNIX };

    if ((geteuid() == 0 && !trusted_root) || !socket_path || !g_path_is_absolute(socket_path) ||
        strlen(socket_path) >= sizeof address.sun_path ||
        g_cancellable_is_cancelled(cancellable))
        return NULL;

    g_strlcpy(address.sun_path, socket_path, sizeof address.sun_path);
    socklen_t address_size = offsetof(struct sockaddr_un, sun_path)
        + strlen(address.sun_path) + 1;
    gint64 deadline = deadline_ms();
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);

    if (fd < 0)
        return NULL;

    if (!connect_socket(fd, &address, address_size, cancellable, deadline)) {
        close(fd);
        return NULL;
    }

    if (trusted_root) {
        struct ucred peer;
        socklen_t size = sizeof peer;

        if (getsockopt(fd, SOL_SOCKET, SO_PEERCRED,
                       &peer, &size) != 0 ||
            size != sizeof peer || peer.uid != 0) {
            close(fd);
            return NULL;
        }
    }

    return start_session(fd, NULL, cancellable, deadline);
}

MaClient *ma_client_connect_cancellable(
    const char *socket_path,
    GCancellable *cancellable)
{
    return connect_session(socket_path, cancellable, FALSE);
}

static gboolean system_socket_trusted(void)
{
    struct stat st;

    if (lstat(FT105_SOCKET_DIR, &st) != 0 ||
        !S_ISDIR(st.st_mode) ||
        st.st_uid != 0 ||
        (st.st_mode & 0777) != 0700)
        return FALSE;

    if (lstat(FT105_SYSTEM_SOCKET, &st) != 0 ||
        !S_ISSOCK(st.st_mode) ||
        st.st_uid != 0 ||
        (st.st_mode & 0777) != 0600)
        return FALSE;

    return TRUE;
}

gboolean ma_client_driver_config_valid(
    const char *worker_path,
    const char *dll_path)
{
    if (geteuid() == 0)
        return TRUE;

    return worker_path != NULL && dll_path != NULL;
}

MaClient *ma_client_open_for_driver(
    const char *worker_path,
    const char *dll_path,
    GCancellable *cancellable)
{
    if (geteuid() != 0)
        return ma_client_open_cancellable(
            worker_path, dll_path, cancellable);

    if (!system_socket_trusted()) {
        g_printerr("[client] Untrusted or missing system socket\n");
        return NULL;
    }

    return connect_session(
        FT105_SYSTEM_SOCKET, cancellable, TRUE);
}

MaClient *ma_client_open_cancellable(
    const char *worker_path,
    const char *dll_path,
    GCancellable *cancellable)
{
    if (cancellable &&
        g_cancellable_is_cancelled(cancellable))
        return NULL;

    if (!worker_path || !dll_path ||
        !g_path_is_absolute(worker_path) ||
        !g_path_is_absolute(dll_path) ||
        geteuid() == 0)
        return NULL;

    int sockets[2];

    if (socketpair(
        AF_UNIX,
        SOCK_STREAM | SOCK_CLOEXEC,
        0, sockets) != 0)
        return NULL;

    int output_fd = dup(sockets[1]);

    if (output_fd < 0) {
        close(sockets[0]);
        close(sockets[1]);
        return NULL;
    }

    GSubprocessLauncher *launcher =
        g_subprocess_launcher_new(
            G_SUBPROCESS_FLAGS_NONE);

    g_subprocess_launcher_take_stdin_fd(
        launcher, sockets[1]);

    g_subprocess_launcher_take_stdout_fd(
        launcher, output_fd);

    GError *error = NULL;

    GSubprocess *process =
        g_subprocess_launcher_spawn(
            launcher, &error,
            worker_path, dll_path, NULL);

    g_object_unref(launcher);

    if (!process) {

        g_printerr(
            "[client] Spawn failed: %s\n",
            error ? error->message : "Unknown");

        g_clear_error(&error);

        close(sockets[0]);

        return NULL;
    }

    MaClient *client = start_session(
        sockets[0], process, cancellable, deadline_ms());

    if (client)
        g_printerr("[client] Worker ready\n");

    return client;
}


MaClient *ma_client_open(
    const char *worker_path,
    const char *dll_path)
{
    return ma_client_open_cancellable(
        worker_path, dll_path, NULL);
}

void ma_client_set_cancellable(
    MaClient *client,
    GCancellable *cancellable)
{
    if (!client)
        return;

    g_set_object(
        &client->cancellable,
        cancellable);
}

void ma_client_close(MaClient *client)
{
    if (!client)
        return;

    if (client->fd >= 0)
        simple_command(client, 'Q', deadline_ms());

    invalidate_connection(client);

    if (client->process) {

        g_subprocess_force_exit(client->process);

        g_subprocess_wait(
            client->process, NULL, NULL);

        g_object_unref(client->process);
    }

    g_clear_object(&client->cancellable);

    g_free(client);
}

int ma_client_enroll_begin(MaClient *client)
{
    return simple_command(client, 'B', deadline_ms());
}

int ma_client_enroll_cancel(MaClient *client)
{
    return simple_command(client, 'C', deadline_ms());
}

int ma_client_enroll_add(
    MaClient *client,
    const uint8_t *image,
    size_t size)
{
    if (!image || size != MA_IMAGE_SIZE)
        return MA_ERROR;

    uint8_t command = 'A';

    gint64 deadline = deadline_ms();

    if (send_data(
        client, &command, 1, deadline) != 0 ||
        send_data(
        client, image, size, deadline) != 0)
        return MA_ERROR;

    return receive_result(client, command, deadline);
}

int ma_client_enroll_finish(
    MaClient *client,
    uint8_t *output,
    size_t capacity,
    size_t *output_size)
{
    if (!output_size)
        return MA_ERROR;

    *output_size = 0;

    if (!output || capacity < MA_TEMPLATE_SIZE)
        return MA_ERROR;

    uint8_t command = 'F';

    gint64 deadline = deadline_ms();

    if (send_data(
        client, &command, 1,
        deadline) != 0)
        return MA_ERROR;

    if (receive_result(client, command, deadline) != MA_OK)
        return MA_ERROR;

    if (receive_data(
        client, output, MA_TEMPLATE_SIZE,
        deadline) != 0) {

        memset(output, 0, MA_TEMPLATE_SIZE);
        return MA_ERROR;
    }

    uint32_t count =
        (uint32_t)output[0] |
        ((uint32_t)output[1] << 8) |
        ((uint32_t)output[2] << 16) |
        ((uint32_t)output[3] << 24);

    if (count != MA_ENROLL_SAMPLES) {

        memset(output, 0, MA_TEMPLATE_SIZE);
        invalidate_connection(client);

        return MA_ERROR;
    }

    *output_size = MA_TEMPLATE_SIZE;

    return MA_OK;
}

int ma_client_verify(
    MaClient *client,
    const uint8_t *image,
    size_t image_size,
    const uint8_t *template_data,
    size_t template_size)
{
    if (!image || !template_data ||
        image_size != MA_IMAGE_SIZE ||
        template_size != MA_TEMPLATE_SIZE)
        return MA_VERIFY_ERROR;

    uint8_t command = 'V';

    gint64 deadline = deadline_ms();

    if (send_data(
        client, &command, 1, deadline) != 0 ||
        send_data(
        client, image, image_size,
        deadline) != 0 ||
        send_data(
        client, template_data, template_size,
        deadline) != 0)
        return MA_VERIFY_ERROR;

    return receive_result(client, command, deadline);
}
