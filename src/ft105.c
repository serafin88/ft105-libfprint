/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 */

#define FP_COMPONENT "ft105"

#include "drivers_api.h"
#include "fpi-image.h"

#include "ma_context.h"
#include "ma_capture.h"
#include "ma_image.h"
#include "ma_client.h"
#include "bio_task.h"
#include "ma_enroll_session.h"
#include "fpi-print.h"

#include <string.h>

struct _FpiDeviceFt105
{
  FpDevice parent;

  MaSensorContext sensor;
  MaCaptureContext capture;
};

G_DECLARE_FINAL_TYPE (FpiDeviceFt105,
                      fpi_device_ft105,
                      FPI, DEVICE_FT105,
                      FpDevice)

G_DEFINE_TYPE (FpiDeviceFt105,
               fpi_device_ft105,
               FP_TYPE_DEVICE)

static const FpIdEntry id_table[] = {
  { .vid = 0x3274, .pid = 0x8002 },
  { .vid = 0, .pid = 0 },
};

typedef enum
{
  INIT_COMMAND,
  INIT_WAIT_READY,
  INIT_CHECK_CHIP,
  INIT_CALIBRATION,
  INIT_GAIN,
  INIT_TABLE,
  INIT_CAL_PARAMETER,
  INIT_COMMIT
} Ft105InitOperation;

typedef struct
{
  Ft105InitOperation operation;
  guint8 command;
  guint8 argument;
} Ft105InitStep;

static const Ft105InitStep init_steps[] = {
  { INIT_COMMAND,       0x8c, 0x00 },
  { INIT_WAIT_READY,    0x00, 0x00 },
  { INIT_CHECK_CHIP,    0x04, 0x00 },
  { INIT_CALIBRATION,   0x00, 0x00 },

  { INIT_COMMAND,       0x8c, 0x00 },
  { INIT_WAIT_READY,    0x00, 0x00 },
  { INIT_CHECK_CHIP,    0x04, 0x00 },

  { INIT_COMMAND,       0x88, 0x00 },
  { INIT_WAIT_READY,    0x00, 0x00 },

  { INIT_COMMAND,       0x10, 0xf0 },
  { INIT_GAIN,          0x14, 0x00 },
  { INIT_TABLE,         0x00, 0x00 },

  { INIT_COMMAND,       0x20, 0x10 },
  { INIT_COMMAND,       0x28, 0x3f },
  { INIT_CAL_PARAMETER, 0x18, 0x00 },
  { INIT_COMMAND,       0x30, 0x00 },
  { INIT_COMMAND,       0x38, 0x01 },
  { INIT_COMMAND,       0x34, 0x59 },

  { INIT_COMMIT,        0x00, 0x00 }
};

typedef enum
{
  INITIALIZE_PREPARE,
  INITIALIZE_SEND,
  INITIALIZE_READ,
  INITIALIZE_PROCESS,
  INITIALIZE_N_STATES
} Ft105InitState;

typedef void (*Ft105InitCallback) (
  FpDevice *device,
  GError *error,
  gpointer user_data);

typedef struct
{
  Ft105InitCallback callback;
  gpointer user_data;

  guint step;
  guint polls;

  guint8 packet[97];
  gsize packet_size;

  guint8 response[MA_CALIBRATION_SIZE];
  gsize response_size;

  guint8 calibration[MA_CALIBRATION_SIZE];
  guint16 reference[MA_FRAME_PIXELS];

  gboolean calibration_valid;

} Ft105InitData;

static void
init_data_free (Ft105InitData *data)
{
  explicit_bzero (data, sizeof *data);
  g_free (data);
}

static GError *
init_error (const gchar *message)
{
  return fpi_device_error_new_msg (
    FP_DEVICE_ERROR_GENERAL,
    "%s", message);
}

static void
init_transfer_cb (
  FpiUsbTransfer *transfer,
  FpDevice *device,
  gpointer user_data,
  GError *error)
{
  (void) device;
  (void) user_data;

  FpiSsm *ssm = transfer->ssm;

  Ft105InitData *data =
    fpi_ssm_get_data (ssm);

  if (error)
    {
      fpi_ssm_mark_failed (ssm, error);
      return;
    }

  if (transfer->actual_length !=
      transfer->length)
    {
      fpi_ssm_mark_failed (
        ssm,
        init_error (
          "FT105 initialization short transfer"));
      return;
    }

  if (fpi_ssm_get_cur_state (ssm) ==
      INITIALIZE_READ)
    {
      if (transfer->actual_length !=
          data->response_size ||
          data->response_size >
          sizeof data->response)
        {
          fpi_ssm_mark_failed (
            ssm,
            init_error (
              "FT105 invalid initialization response"));
          return;
        }

      memcpy (
        data->response,
        transfer->buffer,
        data->response_size);
    }

  fpi_ssm_next_state (ssm);
}

static void
init_state_handler (
  FpiSsm *ssm,
  FpDevice *device)
{
  Ft105InitData *data =
    fpi_ssm_get_data (ssm);

  if (data->step >= G_N_ELEMENTS (init_steps))
    {
      fpi_ssm_mark_failed (
        ssm, init_error ("FT105 invalid init step"));
      return;
    }

  const Ft105InitStep *step =
    &init_steps[data->step];

  switch (fpi_ssm_get_cur_state (ssm))
    {
    case INITIALIZE_PREPARE:
      {
        /*
         * Cancellation is checked between
         * complete USB transactions.
         */
        if (fpi_device_action_is_cancelled (device))
          {
            fpi_ssm_mark_failed (
              ssm,
              g_error_new_literal (
                G_IO_ERROR,
                G_IO_ERROR_CANCELLED,
                "FT105 initialization cancelled"));
            return;
          }

        data->packet_size = 0;
        data->response_size = 0;

        if (step->operation == INIT_COMMIT)
          {
            if (!data->calibration_valid ||
                ma_sensor_ctx_commit_configuration (&FPI_DEVICE_FT105 (device)->sensor, data->calibration,
                  sizeof data->calibration) != 0 ||
                ma_capture_ctx_commit_open (&FPI_DEVICE_FT105 (device)->capture, data->reference,
                  MA_FRAME_PIXELS) != MA_CAPTURE_OK)
              {
                fpi_ssm_mark_failed (
                  ssm,
                  init_error (
                    "FT105 initialization commit failed"));
                return;
              }

            fpi_ssm_mark_completed (ssm);
            return;
          }

        if (step->operation == INIT_CALIBRATION)
          {
            const guint8 packet[] = {
              0x02, 0x00, 0x00, 0x26, 0xa8
            };

            memcpy (
              data->packet, packet,
              sizeof packet);

            data->packet_size = sizeof packet;
            data->response_size =
              MA_CALIBRATION_SIZE;
          }
        else if (step->operation == INIT_TABLE)
          {
            const guint8 header[] = {
              0x00, 0x00, 0x5a, 0x00,
              0x00, 0x00, 0x00, 0x78
            };

            if (!data->calibration_valid)
              {
                fpi_ssm_mark_failed (
                  ssm,
                  init_error (
                    "FT105 calibration missing"));
                return;
              }

            memcpy (
              data->packet, header,
              sizeof header);

            memcpy (
              data->packet + 8,
              data->calibration + 4, 88);

            data->packet[96] = 0xff;

            data->packet_size = 97;
            data->response_size = 0;
          }
        else
          {
            guint8 argument = step->argument;

            if (step->operation == INIT_GAIN ||
                step->operation == INIT_CAL_PARAMETER)
              {
                if (!data->calibration_valid)
                  {
                    fpi_ssm_mark_failed (
                      ssm,
                      init_error (
                        "FT105 calibration missing"));
                    return;
                  }

                argument =
                  data->calibration[
                    step->operation == INIT_GAIN
                      ? 1 : 3];
              }

            const guint8 packet[] = {
              0, 0, 2, 0, 0, 0, 2,
              step->command, argument
            };

            memcpy (
              data->packet, packet,
              sizeof packet);

            data->packet_size = sizeof packet;
            data->response_size = 2;
          }

        fp_dbg (
          "FT105 init step %u/%u",
          data->step + 1,
          (guint) G_N_ELEMENTS (init_steps));

        if (step->operation == INIT_WAIT_READY)
          fpi_ssm_jump_to_state_delayed (
            ssm, INITIALIZE_SEND, 1);
        else
          fpi_ssm_next_state (ssm);

        break;
      }

    case INITIALIZE_SEND:
      {
        FpiUsbTransfer *transfer =
          fpi_usb_transfer_new (device);

        transfer->ssm = ssm;

        fpi_usb_transfer_fill_bulk (
          transfer, 0x03,
          data->packet_size);

        memcpy (
          transfer->buffer,
          data->packet,
          data->packet_size);

        fpi_usb_transfer_submit (
          transfer, 1000, NULL,
          init_transfer_cb, NULL);

        break;
      }

    case INITIALIZE_READ:
      {
        if (!data->response_size)
          {
            fpi_ssm_next_state (ssm);
            break;
          }

        FpiUsbTransfer *transfer =
          fpi_usb_transfer_new (device);

        transfer->ssm = ssm;

        fpi_usb_transfer_fill_bulk (
          transfer, 0x83,
          data->response_size);

        fpi_usb_transfer_submit (
          transfer,
          step->operation == INIT_CALIBRATION
            ? 2000 : 1000,
          NULL,
          init_transfer_cb, NULL);

        break;
      }

    case INITIALIZE_PROCESS:
      {
        if (fpi_device_action_is_cancelled (device))
          {
            fpi_ssm_mark_failed (
              ssm,
              g_error_new_literal (
                G_IO_ERROR,
                G_IO_ERROR_CANCELLED,
                "FT105 initialization cancelled"));
            return;
          }

        if (step->operation == INIT_WAIT_READY)
          {
            guint8 status = data->response[0];

            data->polls++;

            fp_dbg (
              "FT105 ready poll %u: 0x%02x",
              data->polls, status);

            if (status != 0x41 &&
                status != 0x45)
              {
                if (data->polls >= 20)
                  {
                    fpi_ssm_mark_failed (
                      ssm,
                      init_error (
                        "FT105 sensor not ready"));
                    return;
                  }

                fpi_ssm_jump_to_state (
                  ssm, INITIALIZE_PREPARE);

                return;
              }
          }
        else if (step->operation == INIT_CHECK_CHIP)
          {
            if (data->response[0] != 0x58)
              {
                fpi_ssm_mark_failed (
                  ssm,
                  init_error (
                    "FT105 unexpected chip ID"));
                return;
              }
          }
        else if (step->operation == INIT_CALIBRATION)
          {
            memcpy (
              data->calibration,
              data->response,
              MA_CALIBRATION_SIZE);

            if (ma_sensor_validate_calibration (
                  data->calibration,
                  sizeof data->calibration) != 0 ||
                ma_image_decode_reference (
                  data->calibration,
                  sizeof data->calibration,
                  data->reference,
                  MA_FRAME_PIXELS) != 0)
              {
                fpi_ssm_mark_failed (
                  ssm,
                  init_error (
                    "FT105 invalid calibration"));
                return;
              }

            data->calibration_valid = TRUE;
          }

        data->polls = 0;
        data->step++;

        fpi_ssm_jump_to_state (
          ssm, INITIALIZE_PREPARE);

        break;
      }

    default:
      fpi_ssm_mark_failed (
        ssm,
        init_error ("FT105 invalid init state"));

      break;
    }
}

static void
init_completed (
  FpiSsm *ssm,
  FpDevice *device,
  GError *error)
{
  Ft105InitData *data =
    fpi_ssm_get_data (ssm);

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);

      error = g_error_new_literal (
        G_IO_ERROR,
        G_IO_ERROR_CANCELLED,
        "FT105 initialization cancelled");
    }

  if (error)
    {
      ma_capture_ctx_close (
        &FPI_DEVICE_FT105 (device)->capture);
      ma_sensor_ctx_close (
        &FPI_DEVICE_FT105 (device)->sensor);

      fp_dbg ("FT105 async initialization failed");
    }
  else
    {
      fp_dbg ("FT105 async initialization successful");
    }

  data->callback (
    device, error, data->user_data);
}

static void
init_start (
  FpDevice *device,
  Ft105InitCallback callback,
  gpointer user_data)
{
  if (fpi_device_action_is_cancelled (device))
    {
      callback (
        device,
        g_error_new_literal (
          G_IO_ERROR,
          G_IO_ERROR_CANCELLED,
          "FT105 initialization cancelled"),
        user_data);

      return;
    }

  if (ma_sensor_ctx_bind (&FPI_DEVICE_FT105 (device)->sensor, fpi_device_get_usb_device (device)) != 0)
    {
      callback (
        device,
        init_error ("FT105 sensor already in use"),
        user_data);

      return;
    }

  if (ma_sensor_ctx_open (&FPI_DEVICE_FT105 (device)->sensor) != 0)
    {
      ma_sensor_ctx_close (&FPI_DEVICE_FT105 (device)->sensor);

      callback (
        device,
        init_error ("FT105 interface claim failed"),
        user_data);

      return;
    }

  Ft105InitData *data =
    g_new0 (Ft105InitData, 1);

  data->callback = callback;
  data->user_data = user_data;

  FpiSsm *ssm = fpi_ssm_new (
    device,
    init_state_handler,
    INITIALIZE_N_STATES);

  fpi_ssm_set_data (
    ssm, data,
    (GDestroyNotify) init_data_free);

  fpi_ssm_start (
    ssm, init_completed);
}


static void
open_initialized (
  FpDevice *device,
  GError *error,
  gpointer user_data)
{
  (void) user_data;

  fpi_device_open_complete (
    device, error);
}

static void
dev_open (FpDevice *device)
{
  init_start (
    device,
    open_initialized,
    NULL);
}

static void
dev_close (FpDevice *device)
{
  ma_capture_ctx_close (
        &FPI_DEVICE_FT105 (device)->capture);
      ma_sensor_ctx_close (
        &FPI_DEVICE_FT105 (device)->sensor);

  fpi_device_close_complete (device, NULL);
}

typedef enum
{
  SCAN_SEND_GAIN,
  SCAN_READ_GAIN,
  SCAN_SEND_CONFIG,
  SCAN_READ_CONFIG,
  SCAN_SEND_TRIGGER,
  SCAN_READ_TRIGGER,
  SCAN_WAIT,
  SCAN_SEND_IMAGE,
  SCAN_READ_IMAGE,
  SCAN_PROCESS,
  SCAN_N_STATES
} Ft105ScanState;

typedef void (*Ft105ScanCallback) (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data);

typedef struct
{
  Ft105ScanCallback callback;
  gpointer user_data;

  gboolean wait_for_removal;
  gboolean removal_only;

  guint8 gain;
  guint8 raw[MA_RAW_FRAME_SIZE];

  guint stable;
  gint64 deadline;

  gboolean invalidate;

  FpImage *image;
} Ft105ScanData;

static void
scan_data_free (Ft105ScanData *data)
{
  g_clear_object (&data->image);

  memset (data->raw, 0,
          sizeof data->raw);

  g_free (data);
}

static GError *
scan_cancelled_error (void)
{
  return g_error_new_literal (
    G_IO_ERROR,
    G_IO_ERROR_CANCELLED,
    "FT105 capture cancelled");
}

static void
scan_transfer_cb (
  FpiUsbTransfer *transfer,
  FpDevice       *device,
  gpointer        user_data,
  GError         *error)
{
  FpiSsm *ssm = transfer->ssm;

  Ft105ScanData *data =
    fpi_ssm_get_data (ssm);

  (void) device;
  (void) user_data;

  if (error)
    {
      data->invalidate = TRUE;

      fpi_ssm_mark_failed (
        ssm, error);

      return;
    }

  if (transfer->actual_length !=
      transfer->length)
    {
      data->invalidate = TRUE;

      fpi_ssm_mark_failed (
        ssm,
        fpi_device_error_new_msg (
          FP_DEVICE_ERROR_PROTO,
          "FT105 short USB transfer"));

      return;
    }

  if (fpi_ssm_get_cur_state (ssm)
      == SCAN_READ_IMAGE)
    memcpy (
      data->raw,
      transfer->buffer,
      sizeof data->raw);

  fpi_ssm_next_state (ssm);
}

static void
scan_send (
  FpiSsm      *ssm,
  const guint8 *packet,
  gsize         size)
{
  FpDevice *device =
    fpi_ssm_get_device (ssm);

  FpiUsbTransfer *transfer =
    fpi_usb_transfer_new (device);

  transfer->ssm = ssm;

  fpi_usb_transfer_fill_bulk (
    transfer, 0x03, size);

  memcpy (
    transfer->buffer,
    packet, size);

  fpi_usb_transfer_submit (
    transfer,
    1000,
    NULL,
    scan_transfer_cb,
    NULL);
}

static void
scan_command (
  FpiSsm *ssm,
  guint8  command,
  guint8  argument)
{
  const guint8 packet[9] = {
    0, 0, 2, 0, 0, 0, 2,
    command, argument
  };

  scan_send (
    ssm, packet, sizeof packet);
}

static void
scan_read (
  FpiSsm *ssm,
  gsize   size,
  guint   timeout)
{
  FpDevice *device =
    fpi_ssm_get_device (ssm);

  FpiUsbTransfer *transfer =
    fpi_usb_transfer_new (device);

  transfer->ssm = ssm;

  fpi_usb_transfer_fill_bulk (
    transfer, 0x83, size);

  fpi_usb_transfer_submit (
    transfer,
    timeout,
    NULL,
    scan_transfer_cb,
    NULL);
}

static void
scan_state_handler (
  FpiSsm   *ssm,
  FpDevice *device)
{
  Ft105ScanData *data =
    fpi_ssm_get_data (ssm);

  gint state =
    fpi_ssm_get_cur_state (ssm);

  if ((state == SCAN_SEND_GAIN ||
       state == SCAN_PROCESS) &&
      fpi_device_action_is_cancelled (device))
    {
      fp_dbg ("FT105 cancelled at safe frame boundary");

      fpi_ssm_mark_failed (
        ssm, scan_cancelled_error ());

      return;
    }

  if ((state == SCAN_SEND_GAIN ||
       state == SCAN_PROCESS) &&
      g_get_monotonic_time () >= data->deadline)
    {

      fpi_ssm_mark_failed (
        ssm,
        g_error_new_literal (
          G_IO_ERROR,
          G_IO_ERROR_TIMED_OUT,
          "FT105 capture timeout"));

      return;
    }

  switch (state)
    {
    case SCAN_SEND_GAIN:
      scan_command (
        ssm, 0x14, data->gain);
      break;

    case SCAN_READ_GAIN:
      scan_read (ssm, 2, 1000);
      break;

    case SCAN_SEND_CONFIG:
      scan_command (
        ssm, 0x28, 0x3f);
      break;

    case SCAN_READ_CONFIG:
      scan_read (ssm, 2, 1000);
      break;

    case SCAN_SEND_TRIGGER:
      scan_command (
        ssm, 0x50, 0x00);
      break;

    case SCAN_READ_TRIGGER:
      scan_read (ssm, 2, 1000);
      break;

    case SCAN_WAIT:
      fpi_ssm_next_state_delayed (
        ssm, 100);
      break;

    case SCAN_SEND_IMAGE:
      {
        const guint8 packet[9] = {
          0x00, 0x00, 0x02,
          0x00, 0x00, 0x31,
          0x92, 0x74, 0x00
        };

        scan_send (
          ssm, packet, sizeof packet);
      }
      break;

    case SCAN_READ_IMAGE:
      scan_read (
        ssm, MA_RAW_FRAME_SIZE,
        2000);
      break;

    case SCAN_PROCESS:
      {
        int detected =
          ma_capture_ctx_feed_frame (&FPI_DEVICE_FT105 (device)->capture, data->raw,
            sizeof data->raw);

        if (detected < 0)
          {
            data->invalidate = TRUE;

            fpi_ssm_mark_failed (
              ssm,
              fpi_device_error_new (
                FP_DEVICE_ERROR_PROTO));

            return;
          }

        int expected =
          data->wait_for_removal ? 0 : 1;

        guint required_stable =
          data->wait_for_removal ? 2 : 3;

        if (detected == expected)
          data->stable++;
        else
          data->stable = 0;

        fp_dbg (
          "FT105 detection: finger=%d expected=%d stable=%u/%u phase=%s",
          detected,
          expected,
          data->stable,
          required_stable,
          data->wait_for_removal
            ? "REMOVE" : "PLACE");

        if (data->wait_for_removal)
          fpi_device_report_finger_status (
            device,
            detected
              ? FP_FINGER_STATUS_PRESENT
              : FP_FINGER_STATUS_NONE);
        else
          fpi_device_report_finger_status (
            device,
            detected
              ? FP_FINGER_STATUS_PRESENT
              : FP_FINGER_STATUS_NEEDED);

        if (data->stable < required_stable)
          {
            fpi_ssm_jump_to_state_delayed (
              ssm, SCAN_SEND_GAIN, 50);

            return;
          }

        if (data->wait_for_removal)
          {
            if (data->removal_only)
              {
                fpi_ssm_mark_completed (ssm);
                return;
              }

            data->wait_for_removal = FALSE;
            data->stable = 0;

            data->deadline =
              g_get_monotonic_time () +
              30 * G_TIME_SPAN_SECOND;

            fpi_device_report_finger_status (
              device, FP_FINGER_STATUS_NEEDED);

            fp_dbg ("FT105 removal confirmed");
            fp_dbg ("Place finger");

            fpi_ssm_jump_to_state_delayed (
              ssm, SCAN_SEND_GAIN, 50);

            return;
          }

        fpi_device_report_finger_status (
          device, FP_FINGER_STATUS_PRESENT);

        fp_dbg ("FT105 placement confirmed");

        data->image = fp_image_new (
          MA_PROCESSED_WIDTH,
          MA_PROCESSED_HEIGHT);

        int rc =
          ma_capture_ctx_process_current (&FPI_DEVICE_FT105 (device)->capture, data->image->data,
            MA_PROCESSED_SIZE);

        if (rc != MA_CAPTURE_OK)
          {
            g_clear_object (
              &data->image);

            if (rc == MA_CAPTURE_BAD_IMAGE)
              fpi_ssm_mark_failed (
                ssm,
                fpi_device_retry_new (
                  FP_DEVICE_RETRY_CENTER_FINGER));
            else
              fpi_ssm_mark_failed (
                ssm,
                fpi_device_error_new (
                  FP_DEVICE_ERROR_GENERAL));

            return;
          }

        fpi_ssm_mark_completed (ssm);
      }
      break;

    default:
      data->invalidate = TRUE;

      fpi_ssm_mark_failed (
        ssm,
        fpi_device_error_new (
          FP_DEVICE_ERROR_GENERAL));
      break;
    }
}

static void
scan_completed (
  FpiSsm   *ssm,
  FpDevice *device,
  GError   *error)
{
  Ft105ScanData *data =
    fpi_ssm_get_data (ssm);

  if (data->invalidate)
    ma_capture_ctx_invalidate (&FPI_DEVICE_FT105 (device)->capture);

  if (fpi_device_action_is_cancelled (
        device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (error)
    g_clear_object (&data->image);

  fpi_device_report_finger_status (
    device, FP_FINGER_STATUS_NONE);

  data->callback (
    device,
    g_steal_pointer (&data->image),
    error,
    data->user_data);
}

static void
scan_start_failed (
  FpDevice *device,
  Ft105ScanData *data,
  GError *error)
{
  Ft105ScanCallback callback = data->callback;
  gpointer user_data = data->user_data;

  scan_data_free (data);

  callback (device, NULL, error, user_data);
}

static void
scan_begin_ready (
  FpDevice *device,
  Ft105ScanData *data)
{
  if (fpi_device_action_is_cancelled (device))
    {
      scan_start_failed (
        device, data,
        scan_cancelled_error ());
      return;
    }

  if (!ma_capture_ctx_is_ready (&FPI_DEVICE_FT105 (device)->capture) ||
      ma_sensor_ctx_get_gain (&FPI_DEVICE_FT105 (device)->sensor, &data->gain) != 0)
    {
      ma_capture_ctx_invalidate (&FPI_DEVICE_FT105 (device)->capture);

      scan_start_failed (
        device, data,
        fpi_device_error_new_msg (
          FP_DEVICE_ERROR_GENERAL,
          "FT105 capture state not ready"));
      return;
    }

  data->deadline =
    g_get_monotonic_time () +
    30 * G_TIME_SPAN_SECOND;

  FpiSsm *ssm = fpi_ssm_new (
    device,
    scan_state_handler,
    SCAN_N_STATES);

  fpi_ssm_set_data (
    ssm, data,
    (GDestroyNotify) scan_data_free);

  fp_dbg ("%s",
    data->wait_for_removal
      ? "Remove finger"
      : "Place finger");

  fpi_device_report_finger_status (
    device,
    data->wait_for_removal
      ? FP_FINGER_STATUS_NONE
      : FP_FINGER_STATUS_NEEDED);

  fpi_ssm_start (
    ssm, scan_completed);
}

static void
scan_recovered (
  FpDevice *device,
  GError *error,
  gpointer user_data)
{
  Ft105ScanData *data = user_data;

  if (error)
    {
      fp_dbg ("FT105 async recovery failed");

      scan_start_failed (
        device, data, error);
      return;
    }

  fp_dbg ("FT105 async recovery successful");

  scan_begin_ready (device, data);
}

static void
scan_start (
  FpDevice *device,
  gboolean wait_for_removal,
  gboolean removal_only,
  Ft105ScanCallback callback,
  gpointer user_data)
{
  Ft105ScanData *data =
    g_new0 (Ft105ScanData, 1);

  data->callback = callback;
  data->user_data = user_data;
  data->wait_for_removal = wait_for_removal;
  data->removal_only = removal_only;

  if (fpi_device_action_is_cancelled (device))
    {
      scan_start_failed (
        device, data,
        scan_cancelled_error ());
      return;
    }

  if (!ma_capture_ctx_is_ready (&FPI_DEVICE_FT105 (device)->capture))
    {
      fp_dbg ("FT105 starting async recovery");

      ma_capture_ctx_close (
        &FPI_DEVICE_FT105 (device)->capture);
      ma_sensor_ctx_close (
        &FPI_DEVICE_FT105 (device)->sensor);

      init_start (
        device,
        scan_recovered,
        data);

      return;
    }

  scan_begin_ready (device, data);
}

static void
capture_ready (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data)
{
  (void) user_data;

  fpi_device_capture_complete (
    device, image, error);
}

static void
dev_capture (FpDevice *device)
{
  gboolean wait_for_finger = FALSE;

  fpi_device_get_capture_data (
    device, &wait_for_finger);

  if (!wait_for_finger)
    {
      fpi_device_capture_complete (
        device, NULL,
        fpi_device_error_new (
          FP_DEVICE_ERROR_NOT_SUPPORTED));

      return;
    }

  scan_start (
    device, FALSE, FALSE,
    capture_ready, NULL);
}

static GError *
engine_error (void)
{
  return fpi_device_error_new_msg (
    FP_DEVICE_ERROR_GENERAL,
    "FT105 biometric engine failed");
}



typedef struct
{
  MaEnrollSession *session;
  FpPrint *print;

  guint completed;

  guint8 pixels[MA_IMAGE_SIZE];

  guint8 *blob;
  gsize blob_size;

  GError *error;

} Ft105EnrollData;

static void enroll_sample_ready (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data);

static void enroll_finish (
  FpDevice *device,
  Ft105EnrollData *data,
  GError *error);

static void
enroll_data_free (Ft105EnrollData *data)
{
  g_assert (data->session == NULL);

  explicit_bzero (
    data->pixels, sizeof data->pixels);

  if (data->blob)
    {
      explicit_bzero (
        data->blob, MA_TEMPLATE_SIZE);

      g_free (data->blob);
    }

  g_clear_error (&data->error);
  g_clear_object (&data->print);

  g_free (data);
}

static void
enroll_begin_job (
  GTask *task,
  gpointer pointer,
  GCancellable *cancellable)
{
  Ft105EnrollData *data = pointer;

  int rc = ma_enroll_session_begin (
    data->session, cancellable);

  if (g_task_return_error_if_cancelled (task))
    return;

  if (rc != MA_OK)
    {
      g_task_return_new_error (
        task,
        G_IO_ERROR,
        G_IO_ERROR_FAILED,
        "FT105 enrollment startup failed");

      return;
    }

  g_task_return_int (task, rc);
}

static void
enroll_add_job (
  GTask *task,
  gpointer pointer,
  GCancellable *cancellable)
{
  (void) cancellable;

  Ft105EnrollData *data = pointer;

  int rc = ma_enroll_session_add (
    data->session,
    data->pixels,
    sizeof data->pixels);

  explicit_bzero (
    data->pixels, sizeof data->pixels);

  if (g_task_return_error_if_cancelled (task))
    return;

  if (rc != MA_OK &&
      rc != MA_MORE_SAMPLES)
    {
      g_task_return_new_error (
        task,
        G_IO_ERROR,
        G_IO_ERROR_FAILED,
        "FT105 enrollment sample failed");

      return;
    }

  g_task_return_int (task, rc);
}

static void
enroll_finish_job (
  GTask *task,
  gpointer pointer,
  GCancellable *cancellable)
{
  (void) cancellable;

  Ft105EnrollData *data = pointer;

  if (!data->error)
    {
      data->blob =
        g_malloc0 (MA_TEMPLATE_SIZE);

      int rc = ma_enroll_session_finish (
        data->session,
        data->blob,
        MA_TEMPLATE_SIZE,
        &data->blob_size);

      if (rc != MA_OK ||
          data->blob_size != MA_TEMPLATE_SIZE)
        data->error = g_error_new_literal (
          G_IO_ERROR,
          G_IO_ERROR_FAILED,
          "FT105 enrollment commit failed");
    }

  ma_enroll_session_free (data->session);
  data->session = NULL;

  g_task_return_boolean (task, TRUE);
}

static void
enroll_finish_completed (
  GObject *source,
  GAsyncResult *result,
  gpointer pointer)
{
  FpDevice *device = FP_DEVICE (source);

  Ft105EnrollData *data = pointer;

  GError *task_error = NULL;

  FpPrint *print = NULL;

  if (!g_task_propagate_boolean (
        G_TASK (result), &task_error))
    {
      g_clear_error (&data->error);
      data->error = task_error;
    }

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&data->error);
      data->error = scan_cancelled_error ();
    }

  if (!data->error)
    {
      if (!data->blob ||
          data->blob_size != MA_TEMPLATE_SIZE)
        data->error = engine_error ();
      else
        {
          fpi_print_set_type (
            data->print, FPI_PRINT_RAW);

          GVariant *array =
            g_variant_new_fixed_array (
              G_VARIANT_TYPE_BYTE,
              data->blob,
              data->blob_size,
              1);

          g_object_set (
            data->print,
            "fpi-data",
            g_variant_new ("(@ay)", array),
            NULL);

          print = g_object_ref (data->print);
        }
    }

  GError *error =
    g_steal_pointer (&data->error);

  enroll_data_free (data);

  fp_dbg ("FT105 asynchronous enrollment finished");

  fpi_device_enroll_complete (
    device, print, error);
}

static void
enroll_finish (
  FpDevice *device,
  Ft105EnrollData *data,
  GError *error)
{
  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (!error &&
      data->completed != MA_ENROLL_SAMPLES)
    error = engine_error ();

  data->error = error;

  explicit_bzero (
    data->pixels, sizeof data->pixels);

  /*
   * Cleanup must run even when the action
   * has already been cancelled.
   */

  bio_task_run (
    G_OBJECT (device),
    NULL,
    enroll_finish_job,
    data,
    NULL,
    enroll_finish_completed,
    data);
}

static void
enroll_begin_completed (
  GObject *source,
  GAsyncResult *result,
  gpointer pointer)
{
  FpDevice *device = FP_DEVICE (source);

  Ft105EnrollData *data = pointer;

  GError *error = NULL;

  int rc = g_task_propagate_int (
    G_TASK (result), &error);

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (error || rc != MA_OK)
    {
      enroll_finish (
        device, data,
        error ? error : engine_error ());

      return;
    }

  fp_dbg ("FT105 asynchronous enrollment ready");

  scan_start (
    device,
    TRUE,
    FALSE,
    enroll_sample_ready,
    data);
}

static void
enroll_add_completed (
  GObject *source,
  GAsyncResult *result,
  gpointer pointer)
{
  FpDevice *device = FP_DEVICE (source);

  Ft105EnrollData *data = pointer;

  GError *error = NULL;

  int rc = g_task_propagate_int (
    G_TASK (result), &error);

  explicit_bzero (
    data->pixels, sizeof data->pixels);

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  int expected =
    data->completed + 1 == MA_ENROLL_SAMPLES
      ? MA_OK : MA_MORE_SAMPLES;

  if (error || rc != expected)
    {
      enroll_finish (
        device, data,
        error ? error : engine_error ());

      return;
    }

  data->completed++;

  fpi_device_enroll_progress (
    device, data->completed,
    NULL, NULL);

  if (fpi_device_action_is_cancelled (device))
    {
      enroll_finish (
        device, data,
        scan_cancelled_error ());

      return;
    }

  if (data->completed == MA_ENROLL_SAMPLES)
    {
      enroll_finish (
        device, data, NULL);

      return;
    }

  scan_start (
    device,
    TRUE,
    FALSE,
    enroll_sample_ready,
    data);
}

static void
enroll_sample_ready (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data)
{
  Ft105EnrollData *data = user_data;

  g_autoptr(FpImage) sample = image;

  gsize image_size = 0;

  const guint8 *pixels = NULL;

  if (sample)
    pixels = fp_image_get_data (
      sample, &image_size);

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (error)
    {
      if (sample && image_size == MA_IMAGE_SIZE)
        explicit_bzero (
          sample->data, image_size);

      if (g_error_matches (
            error,
            FP_DEVICE_RETRY,
            FP_DEVICE_RETRY_CENTER_FINGER))
        {
          fpi_device_enroll_progress (
            device, data->completed,
            NULL, error);

          scan_start (
            device,
            TRUE,
            FALSE,
            enroll_sample_ready,
            data);

          return;
        }

      enroll_finish (
        device, data, error);

      return;
    }

  if (!pixels ||
      image_size != MA_IMAGE_SIZE)
    {
      enroll_finish (
        device, data, engine_error ());

      return;
    }

  memcpy (
    data->pixels, pixels, image_size);

  explicit_bzero (
    sample->data, image_size);

  fp_dbg (
    "FT105 asynchronous enrollment ADD %u",
    data->completed + 1);

  bio_task_run (
    G_OBJECT (device),
    fpi_device_get_cancellable (device),
    enroll_add_job,
    data,
    NULL,
    enroll_add_completed,
    data);
}

static void
dev_enroll (FpDevice *device)
{
  FpPrint *print = NULL;

  fpi_device_get_enroll_data (
    device, &print);

  if (fpi_device_action_is_cancelled (device))
    {
      fpi_device_enroll_complete (
        device, NULL,
        scan_cancelled_error ());

      return;
    }

  if (!print)
    {
      fpi_device_enroll_complete (
        device, NULL,
        fpi_device_error_new (
          FP_DEVICE_ERROR_DATA_INVALID));

      return;
    }

  const gchar *worker =
    g_getenv ("FT105_WORKER");

  const gchar *dll =
    g_getenv ("FT105_ENGINE_DLL");

  if (!ma_client_driver_config_valid (worker, dll))
    {
      fpi_device_enroll_complete (
        device, NULL, engine_error ());

      return;
    }

  Ft105EnrollData *data =
    g_new0 (Ft105EnrollData, 1);

  data->print = g_object_ref (print);

  data->session = ma_enroll_session_new (
    worker, dll);

  if (!data->session)
    {
      enroll_data_free (data);

      fpi_device_enroll_complete (
        device, NULL, engine_error ());

      return;
    }

  fp_dbg ("FT105 asynchronous enrollment BEGIN");

  bio_task_run (
    G_OBJECT (device),
    fpi_device_get_cancellable (device),
    enroll_begin_job,
    data,
    NULL,
    enroll_begin_completed,
    data);
}


static GVariant *
get_template_array (FpPrint *print);

typedef struct
{
  gchar *worker;
  gchar *dll;
  guint8 pixels[MA_IMAGE_SIZE];
  guint8 blob[MA_TEMPLATE_SIZE];
} Ft105VerifyJob;

static void
verify_job_free (gpointer pointer)
{
  Ft105VerifyJob *job = pointer;

  memset (job->pixels, 0, sizeof job->pixels);
  memset (job->blob, 0, sizeof job->blob);

  g_free (job->worker);
  g_free (job->dll);
  g_free (job);
}

static void
verify_job_run (
  GTask *task,
  gpointer user_data,
  GCancellable *cancellable)
{
  Ft105VerifyJob *job = user_data;

  int result = MA_VERIFY_ERROR;

  MaClient *client =
    ma_client_open_for_driver (
      job->worker,
      job->dll,
      cancellable);

  if (client)
    {
      result = ma_client_verify (
        client,
        job->pixels,
        sizeof job->pixels,
        job->blob,
        sizeof job->blob);

      ma_client_close (client);
    }

  memset (job->pixels, 0, sizeof job->pixels);
  memset (job->blob, 0, sizeof job->blob);

  if (g_task_return_error_if_cancelled (task))
    return;

  if (result != MA_MATCH &&
      result != MA_NO_MATCH)
    {
      g_task_return_new_error (
        task,
        G_IO_ERROR,
        G_IO_ERROR_FAILED,
        "FT105 biometric worker failed");

      return;
    }

  g_task_return_int (task, result);
}

static void
verify_finish (
  FpDevice *device,
  int result,
  GError *error)
{
  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (error)
    {
      if (error->domain == FP_DEVICE_RETRY)
        {
          fpi_device_verify_report (
            device, FPI_MATCH_ERROR,
            NULL, error);

          fpi_device_verify_complete (
            device, NULL);
        }
      else
        fpi_device_verify_complete (
          device, error);

      return;
    }

  if (result != MA_MATCH &&
      result != MA_NO_MATCH)
    {
      fpi_device_verify_complete (
        device, engine_error ());

      return;
    }

  fpi_device_verify_report (
    device,
    result == MA_MATCH
      ? FPI_MATCH_SUCCESS
      : FPI_MATCH_FAIL,
    NULL, NULL);

  fpi_device_verify_complete (
    device, NULL);
}

static void
verify_job_completed (
  GObject *source,
  GAsyncResult *async_result,
  gpointer user_data)
{
  (void) user_data;

  FpDevice *device = FP_DEVICE (source);

  GError *error = NULL;

  int result = g_task_propagate_int (
    G_TASK (async_result),
    &error);

  fp_dbg ("FT105 asynchronous verify finished");

  verify_finish (
    device, result, error);
}

static void
verify_sample_ready (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data)
{
  g_autoptr(GVariant) array = user_data;
  g_autoptr(FpImage) sample = image;

  gsize image_size = 0;
  gsize blob_size = 0;

  const guint8 *pixels = NULL;
  const guint8 *blob = NULL;

  const gchar *worker = NULL;
  const gchar *dll = NULL;

  Ft105VerifyJob *job = NULL;

  if (error)
    goto failed;

  if (fpi_device_action_is_cancelled (device))
    {
      error = scan_cancelled_error ();
      goto failed;
    }

  if (!sample)
    goto failed;

  pixels = fp_image_get_data (
    sample, &image_size);

  blob = g_variant_get_fixed_array (
    array, &blob_size, 1);

  if (!pixels ||
      image_size != MA_IMAGE_SIZE ||
      !blob ||
      blob_size != MA_TEMPLATE_SIZE)
    goto failed;

  worker = g_getenv ("FT105_WORKER");
  dll = g_getenv ("FT105_ENGINE_DLL");

  if (!ma_client_driver_config_valid (worker, dll))
    goto failed;

  job = g_new0 (Ft105VerifyJob, 1);

  job->worker = g_strdup (worker);
  job->dll = g_strdup (dll);

  memcpy (job->pixels, pixels, image_size);
  memcpy (job->blob, blob, blob_size);

  memset (sample->data, 0, image_size);

  fp_dbg ("FT105 asynchronous verify started");

  bio_task_run (
    G_OBJECT (device),
    fpi_device_get_cancellable (device),
    verify_job_run,
    job,
    verify_job_free,
    verify_job_completed,
    NULL);

  return;

failed:
  if (sample)
    {
      fp_image_get_data (sample, &image_size);

      if (image_size == MA_IMAGE_SIZE)
        memset (sample->data, 0, image_size);
    }

  verify_finish (
    device,
    MA_VERIFY_ERROR,
    error ? error : engine_error ());
}

static void
dev_verify (FpDevice *device)
{
  FpPrint *print = NULL;

  fpi_device_get_verify_data (
    device, &print);

  GVariant *array =
    get_template_array (print);

  if (!array)
    {
      fpi_device_verify_complete (
        device,
        fpi_device_error_new (
          FP_DEVICE_ERROR_DATA_INVALID));

      return;
    }

  scan_start (
    device,
    TRUE,
    FALSE,
    verify_sample_ready,
    array);
}

static GVariant *
get_template_array (FpPrint *print)
{
  g_autoptr(GVariant) data = NULL;

  g_object_get (
    print, "fpi-data", &data, NULL);

  if (!data ||
      !g_variant_is_of_type (
        data, G_VARIANT_TYPE ("(ay)")))
    return NULL;

  GVariant *array = NULL;

  g_variant_get (
    data, "(@ay)", &array);

  gsize size = 0;

  const guint8 *blob =
    g_variant_get_fixed_array (
      array, &size, 1);

  if (!blob ||
      size != MA_TEMPLATE_SIZE ||
      blob[0] != MA_ENROLL_SAMPLES ||
      blob[1] != 0 ||
      blob[2] != 0 ||
      blob[3] != 0)
    {
      g_variant_unref (array);
      return NULL;
    }

  return array;
}

typedef struct
{
  gchar *worker;
  gchar *dll;
  guint8 pixels[MA_IMAGE_SIZE];
  GPtrArray *templates;
} Ft105IdentifyJob;

static void
identify_blob_free (gpointer pointer)
{
  if (!pointer)
    return;

  memset (pointer, 0, MA_TEMPLATE_SIZE);
  g_free (pointer);
}

static void
identify_job_free (gpointer pointer)
{
  Ft105IdentifyJob *job = pointer;

  memset (job->pixels, 0, sizeof job->pixels);

  g_clear_pointer (
    &job->templates, g_ptr_array_unref);

  g_free (job->worker);
  g_free (job->dll);
  g_free (job);
}

static void
identify_job_run (
  GTask *task,
  gpointer user_data,
  GCancellable *cancellable)
{
  Ft105IdentifyJob *job = user_data;

  /*
   * Return values:
   * 0     = no match
   * 1..N  = matching candidate index + 1
   * error = failed or cancelled operation
   */

  gint result = 0;
  gboolean failed = FALSE;

  for (guint i = 0; i < job->templates->len; i++)
    {
      if (cancellable &&
          g_cancellable_is_cancelled (cancellable))
        break;

      const guint8 *blob =
        g_ptr_array_index (
          job->templates, i);

      MaClient *client =
        ma_client_open_for_driver (
          job->worker,
          job->dll,
          cancellable);

      if (!client)
        {
          failed = TRUE;
          break;
        }

      int rc = ma_client_verify (
        client,
        job->pixels,
        sizeof job->pixels,
        blob,
        MA_TEMPLATE_SIZE);

      ma_client_close (client);

      if (rc == MA_MATCH)
        {
          result = (gint) i + 1;
          break;
        }

      if (rc != MA_NO_MATCH)
        {
          failed = TRUE;
          break;
        }
    }

  memset (job->pixels, 0, sizeof job->pixels);

  g_ptr_array_set_size (job->templates, 0);

  if (g_task_return_error_if_cancelled (task))
    return;

  if (failed)
    {
      g_task_return_new_error (
        task,
        G_IO_ERROR,
        G_IO_ERROR_FAILED,
        "FT105 identification worker failed");

      return;
    }

  g_task_return_int (task, result);
}

static void
identify_finish (
  FpDevice *device,
  gint result,
  GError *error)
{
  FpPrint *match = NULL;

  if (fpi_device_action_is_cancelled (device))
    {
      g_clear_error (&error);
      error = scan_cancelled_error ();
    }

  if (!error && result != 0)
    {
      GPtrArray *prints = NULL;

      fpi_device_get_identify_data (
        device, &prints);

      if (result < 0 ||
          !prints ||
          (guint) result > prints->len)
        error = engine_error ();
      else
        match = g_ptr_array_index (
          prints, result - 1);
    }

  if (error)
    {
      if (error->domain == FP_DEVICE_RETRY)
        {
          fpi_device_identify_report (
            device, NULL, NULL, error);

          fpi_device_identify_complete (
            device, NULL);
        }
      else
        fpi_device_identify_complete (
          device, error);

      return;
    }

  fp_dbg ("Identification: %s",
    match ? "MATCH" : "NO MATCH");

  fpi_device_identify_report (
    device, match, NULL, NULL);

  fpi_device_identify_complete (
    device, NULL);
}

static void
identify_job_completed (
  GObject *source,
  GAsyncResult *async_result,
  gpointer user_data)
{
  (void) user_data;

  FpDevice *device = FP_DEVICE (source);

  GError *error = NULL;

  gint result = g_task_propagate_int (
    G_TASK (async_result), &error);

  fp_dbg ("FT105 asynchronous identify finished");

  identify_finish (
    device, result, error);
}

static void
identify_sample_ready (
  FpDevice *device,
  FpImage *image,
  GError *error,
  gpointer user_data)
{
  g_autoptr(GPtrArray) templates = user_data;
  g_autoptr(FpImage) sample = image;

  GPtrArray *prints = NULL;

  gsize image_size = 0;

  const guint8 *pixels = NULL;

  const gchar *worker = NULL;
  const gchar *dll = NULL;

  Ft105IdentifyJob *job = NULL;

  if (error)
    goto failed;

  if (fpi_device_action_is_cancelled (device))
    {
      error = scan_cancelled_error ();
      goto failed;
    }

  if (!sample)
    goto failed;

  pixels = fp_image_get_data (
    sample, &image_size);

  if (!pixels || image_size != MA_IMAGE_SIZE)
    goto failed;

  fpi_device_get_identify_data (
    device, &prints);

  if (!prints ||
      prints->len != templates->len ||
      templates->len > G_MAXINT)
    {
      error = fpi_device_error_new (
        FP_DEVICE_ERROR_DATA_INVALID);

      goto failed;
    }

  worker = g_getenv ("FT105_WORKER");
  dll = g_getenv ("FT105_ENGINE_DLL");

  if (!ma_client_driver_config_valid (worker, dll))
    goto failed;

  job = g_new0 (Ft105IdentifyJob, 1);

  job->worker = g_strdup (worker);
  job->dll = g_strdup (dll);

  job->templates =
    g_ptr_array_new_with_free_func (
      identify_blob_free);

  memcpy (job->pixels, pixels, image_size);

  for (guint i = 0; i < templates->len; i++)
    {
      GVariant *array =
        g_ptr_array_index (templates, i);

      gsize size = 0;

      const guint8 *blob =
        g_variant_get_fixed_array (
          array, &size, 1);

      if (!blob || size != MA_TEMPLATE_SIZE)
        {
          error = fpi_device_error_new (
            FP_DEVICE_ERROR_DATA_INVALID);

          goto failed;
        }

      g_ptr_array_add (
        job->templates,
        g_memdup2 (blob, size));
    }

  memset (sample->data, 0, image_size);

  fp_dbg (
    "FT105 asynchronous identify started (%u candidates)",
    job->templates->len);

  bio_task_run (
    G_OBJECT (device),
    fpi_device_get_cancellable (device),
    identify_job_run,
    job,
    identify_job_free,
    identify_job_completed,
    NULL);

  return;

failed:
  if (job)
    identify_job_free (job);

  if (sample)
    {
      fp_image_get_data (sample, &image_size);

      if (image_size == MA_IMAGE_SIZE)
        memset (sample->data, 0, image_size);
    }

  identify_finish (
    device,
    0,
    error ? error : engine_error ());
}

static void
dev_identify (FpDevice *device)
{
  GPtrArray *prints = NULL;

  g_autoptr(GPtrArray) templates =
    g_ptr_array_new_with_free_func (
      (GDestroyNotify) g_variant_unref);

  fpi_device_get_identify_data (
    device, &prints);

  if (fpi_device_action_is_cancelled (device))
    {
      fpi_device_identify_complete (
        device, scan_cancelled_error ());

      return;
    }

  if (!prints)
    {
      fpi_device_identify_complete (
        device,
        fpi_device_error_new (
          FP_DEVICE_ERROR_DATA_INVALID));

      return;
    }

  for (guint i = 0; i < prints->len; i++)
    {
      FpPrint *candidate =
        g_ptr_array_index (prints, i);

      GVariant *array =
        get_template_array (candidate);

      if (!array)
        {
          fpi_device_identify_complete (
            device,
            fpi_device_error_new_msg (
              FP_DEVICE_ERROR_DATA_INVALID,
              "FT105 invalid template %u", i));

          return;
        }

      g_ptr_array_add (templates, array);
    }

  if (prints->len == 0)
    {
      fpi_device_identify_report (
        device, NULL, NULL, NULL);

      fpi_device_identify_complete (
        device, NULL);

      return;
    }

  scan_start (
    device,
    TRUE,
    FALSE,
    identify_sample_ready,
    g_steal_pointer (&templates));
}


static void
suspend_wait_idle (
  FpDevice *device,
  gpointer  user_data)
{
  (void) user_data;

  if (fpi_device_get_current_action (device)
      != FPI_DEVICE_ACTION_NONE)
    {
      fpi_device_add_timeout (
        device,
        10,
        suspend_wait_idle,
        NULL,
        NULL);

      return;
    }

  ma_capture_ctx_invalidate (
    &FPI_DEVICE_FT105 (device)->capture);

  fp_dbg ("FT105 suspend: active operation finished");
  fp_dbg ("FT105 suspend: capture context invalidated");

  fpi_device_suspend_complete (
    device, NULL);
}

static void
dev_suspend (FpDevice *device)
{
  fp_dbg ("FT105 suspend requested");

  if (fpi_device_get_current_action (device)
      != FPI_DEVICE_ACTION_NONE)
    {
      GCancellable *cancellable =
        fpi_device_get_cancellable (device);

      if (cancellable)
        g_cancellable_cancel (cancellable);
    }

  fpi_device_add_timeout (
    device,
    10,
    suspend_wait_idle,
    NULL,
    NULL);
}

static void
dev_resume (FpDevice *device)
{
  ma_capture_ctx_invalidate (
    &FPI_DEVICE_FT105 (device)->capture);

  fp_dbg ("FT105 resume: capture context invalidated");

  fpi_device_resume_complete (device, NULL);
}

static void
fpi_device_ft105_init (FpiDeviceFt105 *self)
{
  (void) self;
}

static void
fpi_device_ft105_class_init (
  FpiDeviceFt105Class *klass)
{
  FpDeviceClass *dev_class =
    FP_DEVICE_CLASS (klass);

  dev_class->id = "ft105";
  dev_class->full_name =
    "Microarray FT105 Fingerprint Reader";

  dev_class->type = FP_DEVICE_TYPE_USB;
  dev_class->id_table = id_table;

  dev_class->nr_enroll_stages = 15;
  dev_class->scan_type = FP_SCAN_TYPE_PRESS;

  dev_class->open = dev_open;
  dev_class->close = dev_close;
  dev_class->capture = dev_capture;
  dev_class->enroll = dev_enroll;
  dev_class->verify = dev_verify;
  dev_class->identify = dev_identify;
  dev_class->suspend = dev_suspend;
  dev_class->resume = dev_resume;
  dev_class->resume_when_idle = TRUE;

  fpi_device_class_auto_initialize_features (
    dev_class);
}
