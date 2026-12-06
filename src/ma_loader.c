/*
 * SPDX-License-Identifier: LGPL-2.1-or-later
 * Copyright (C) 2026 Tomas Vafek (FT105 contributions)
 *
 * Derived from the FT9201 loader by OMGrant.
 * Original project:
 * https://github.com/OMGrant/ft9201-libfprint
 * Reference commit:
 * fcf5499c6ddadf0d2a03be14b173609e760a7ec6
 * Modified for Microarray FT105, December 6, 2026.
 */

// Native PE loader for the Microarray FT105 fingerprint engine.
// Runs MicroarrayFingerprintAdapter.dll without Wine inside the
// dedicated, isolated engine worker process.
//
// Provides a limited Windows x64 runtime environment, including
// TEB, TLS, FLS and required Windows API compatibility functions.
// This is not a general-purpose Windows compatibility layer.
//
// Build using scripts/build.sh.

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdarg.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <asm/prctl.h>

typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
#define MS __attribute__((ms_abi))
#define DLL_PROCESS_ATTACH 1

static u8 *g_image;          // mapped image base
static u64 g_imagebase;      // preferred base 0x180000000
static const char *g_dllpath;

// ---------- tiny PE structures (only fields we use) ----------
#pragma pack(push,1)
typedef struct { u16 e_magic; u8 pad[58]; u32 e_lfanew; } DOS;
typedef struct {
  u32 Signature; u16 Machine, NumSecs; u32 TimeStamp, PtrSym, NumSym; u16 OptSize, Chars;
} FILEHDR;
typedef struct { u8 Name[8]; u32 VSize, VAddr, RawSize, RawPtr; u32 pad[3]; u16 pad2[2]; u32 Chars; } SEC;
#pragma pack(pop)

static u8 *g_file; static long g_filelen;
static u32 f32(u64 o){ return *(u32*)(g_file+o); }
static u64 f64(u64 o){ return *(u64*)(g_file+o); }
static u16 f16(u64 o){ return *(u16*)(g_file+o); }

// ---------- fake TEB / gs ----------
static u8 g_teb[0x2000];
static u8 g_peb[0x1000];
static void *g_tls_array[64];
static u8  g_tls_block[0x2000];

static int set_gs(void *base){ return syscall(SYS_arch_prctl, ARCH_SET_GS, base); }

// ---------- import shim table ----------
typedef struct { const char *name; void *fn; } Shim;
static Shim shims[128]; static int nshims;
static void reg(const char*n, void*f){ if(nshims>=(int)(sizeof shims/sizeof*shims)){fprintf(stderr,"ft_engine: shim table full (%d) — raise shims[]\n",nshims);abort();} shims[nshims].name=n; shims[nshims].fn=f; nshims++; }
static void* find_shim(const char*n){ for(int i=0;i<nshims;i++) if(!strcmp(shims[i].name,n)) return shims[i].fn; return 0; }

// ================= SHIMS (all MS ABI) =================
static u32 g_lasterr=0;

void ma_set_last_error(uint32_t error)
{
    g_lasterr = error;
}

static void MS sh_SetLastError(u32 e){ g_lasterr=e; }
static u32  MS sh_GetLastError(void){ return g_lasterr; }

static void* MS sh_GetProcessHeap(void){ return (void*)0x100; }
static void* MS sh_HeapAlloc(void*h,u32 flags,u64 size){ void*p=malloc(size?size:1); if(p&&(flags&8)) memset(p,0,size); return p; }
static int   MS sh_HeapFree(void*h,u32 f,void*p){ free(p); return 1; }
static void* MS sh_HeapReAlloc(void*h,u32 f,void*p,u64 s){ return realloc(p,s); }
static u64   MS sh_HeapSize(void*h,u32 f,void*p){ return 0; }
static int   MS sh_HeapValidate(void*h,u32 f,void*p){ return 1; }
static int   MS sh_HeapQueryInformation(void*h,int c,void*b,u64 l,u64*r){ return 0; }

static void MS sh_InitCS(void*p){ }
static u32  MS sh_InitCSSpin(void*p,u32 s){ return 1; }
static void MS sh_EnterCS(void*p){ }
static void MS sh_LeaveCS(void*p){ }
static void MS sh_DeleteCS(void*p){ }
static void MS sh_InitSList(void*p){ memset(p,0,16); }
static void* MS sh_FlushSList(void*p){ return 0; }

// TLS
static u32 g_tls_next=1; static void* g_tls_vals[1088];
static u32  MS sh_TlsAlloc(void){ return g_tls_next++; }
static int  MS sh_TlsFree(u32 i){ return 1; }
static void* MS sh_TlsGetValue(u32 i){ g_lasterr=0; return i<1088?g_tls_vals[i]:0; }
static int  MS sh_TlsSetValue(u32 i,void*v){ if(i<1088) g_tls_vals[i]=v; return 1; }


// FLS support for the single-threaded engine worker.
#define MA_FLS_SLOTS 128
#define MA_FLS_OUT_OF_INDEXES UINT32_MAX

typedef void (MS *MaFlsCallback)(void *);

typedef struct {
    unsigned int state;
    void *value;
    MaFlsCallback callback;
} MaFlsSlot;

static MaFlsSlot g_fls[MA_FLS_SLOTS];

static u32 MS sh_FlsAlloc(MaFlsCallback callback)
{
    for (u32 i = 0; i < MA_FLS_SLOTS; i++) {
        if (g_fls[i].state == 0) {
            g_fls[i].state = 1;
            g_fls[i].value = NULL;
            g_fls[i].callback = callback;
            return i;
        }
    }

    g_lasterr = 8; // ERROR_NOT_ENOUGH_MEMORY
    return MA_FLS_OUT_OF_INDEXES;
}

static int MS sh_FlsSetValue(u32 index, void *value)
{
    if (index >= MA_FLS_SLOTS || g_fls[index].state != 1) {
        g_lasterr = 87; // ERROR_INVALID_PARAMETER
        return 0;
    }

    g_fls[index].value = value;
    return 1;
}

static void *MS sh_FlsGetValue(u32 index)
{
    if (index >= MA_FLS_SLOTS || g_fls[index].state != 1) {
        g_lasterr = 87;
        return NULL;
    }

    g_lasterr = 0;
    return g_fls[index].value;
}

static int MS sh_FlsFree(u32 index)
{
    if (index >= MA_FLS_SLOTS || g_fls[index].state != 1) {
        g_lasterr = 87;
        return 0;
    }

    MaFlsCallback callback = g_fls[index].callback;
    void *value = g_fls[index].value;

    // Reserve the slot until its callback has completed.
    g_fls[index].state = 2;
    g_fls[index].value = NULL;
    g_fls[index].callback = NULL;

    if (callback && value)
        callback(value);

    g_fls[index].state = 0;
    return 1;
}

// process/thread/module
static void* MS sh_GetCurrentProcess(void){ return (void*)-1; }
static u32  MS sh_GetCurrentProcessId(void){ return 1234; }
static u32  MS sh_GetCurrentThreadId(void){ return 5678; }
static void* MS sh_GetModuleHandleW(void*n){ return (void*)g_image; }
static void* MS sh_GetModuleHandleA(void*n){ return (void*)g_image; }
static int  MS sh_GetModuleHandleExW(u32 f,void*n,void**h){ if(h)*h=(void*)g_image; return 1; }
static u32  MS sh_GetModuleFileNameA(void*m,char*b,u32 n){ strncpy(b,g_dllpath,n); return strlen(g_dllpath); }
static u32  MS sh_GetModuleFileNameW(void*m,u16*b,u32 n){ u32 i=0; for(;g_dllpath[i]&&i<n-1;i++) b[i]=g_dllpath[i]; b[i]=0; return i; }
static void* MS sh_LoadLibraryExW(void*n,void*h,u32 f){ return (void*)0x1000; }
static int  MS sh_FreeLibrary(void*h){ return 1; }
static void* MS sh_GetProcAddress(void*h,const char*n){ if((u64)n>>16==0) return 0; /*by ordinal*/ return find_shim(n); }

// console/file → route engine logs to stderr so we SEE its [Engine] output
static void* MS sh_GetStdHandle(u32 n){ return (void*)(u64)(n?n:1); }
static int  MS sh_SetStdHandle(u32 n,void*h){ return 1; }
static u32  MS sh_GetFileType(void*h){ return 2; /*CHAR*/ }
static int  MS sh_GetConsoleMode(void*h,u32*m){ if(m)*m=0; return 1; }
static u32  MS sh_GetConsoleCP(void){ return 437; }
static u32  MS sh_GetConsoleOutputCP(void){ return 437; }
static int  MS sh_WriteFile(void*h,const void*b,u32 n,u32*wr,void*o){ fwrite(b,1,n,stderr); if(wr)*wr=n; return 1; }
static int  MS sh_WriteConsoleW(void*h,const u16*b,u32 n,u32*wr,void*r){ for(u32 i=0;i<n;i++) fputc(b[i]&0xff,stderr); if(wr)*wr=n; return 1; }
static void MS sh_OutputDebugStringA(const char*s){ fprintf(stderr,"%s",s?s:""); }
static void MS sh_OutputDebugStringW(const u16*s){ if(s)for(;*s;s++) fputc(*s&0xff,stderr); }
static int  MS sh_FlushFileBuffers(void*h){ return 1; }
static void* MS sh_CreateFileW(void*n,u32 a,u32 s,void*sa,u32 c,u32 fl,void*t){ g_lasterr=2; return (void*)-1; } // config absent → graceful
static int  MS sh_SetFilePointerEx(void*h,long long d,void*np,u32 m){ return 0; }
static int  MS sh_CloseHandle(void*h){ return 1; }
static void* MS sh_FindFirstFileExA(void*n,int i,void*d,int o,void*s,u32 f){ return (void*)-1; }
static int  MS sh_FindNextFileA(void*h,void*d){ return 0; }
static int  MS sh_FindClose(void*h){ return 1; }
static u32  MS sh_GetSystemDirectoryA(char*b,u32 n){ strncpy(b,"C:\\Windows\\System32",n); return 19; }

// sync / events → the engine's global lock
static void* MS sh_CreateEventW(void*sa,int man,int init,void*name){ return (void*)0x2000; }
static int  MS sh_SetEvent(void*h){ return 1; }
static int  MS sh_ResetEvent(void*h){ return 1; }
static u32  MS sh_WaitForSingleObject(void*h,u32 ms){ return 0; /*WAIT_OBJECT_0*/ }
static u32  MS sh_WaitForSingleObjectEx(void*h,u32 ms,int a){ return 0; }
static void* MS sh_CreateThread(void*sa,u64 st,void*fn,void*arg,u32 fl,u32*id){ if(id)*id=4321; return (void*)0x3000; }
static int  MS sh_DeviceIoControl(void*h,u32 c,void*ib,u32 il,void*ob,u32 ol,u32*ret,void*ov){ return 0; }

// locale / codepage (ucrt init)
static u32  MS sh_GetACP(void){ return 1252; }
static u32  MS sh_GetOEMCP(void){ return 437; }
static int  MS sh_GetCPInfo(u32 cp,void*info){ if(info){ u8*p=info; *(u32*)p=1; p[4]=0; p[5]=0; } return 1; }
static int  MS sh_IsValidCodePage(u32 cp){ return 1; }
static int  MS sh_MultiByteToWideChar(u32 cp,u32 f,const char*mb,int mbc,u16*wc,int wcc){
  if(mbc<0) mbc=strlen(mb)+1;
  if(wcc==0) return mbc;
  int n=mbc<wcc?mbc:wcc;
  for(int i=0;i<n;i++) wc[i]=(u8)mb[i];
  return n; }
static int  MS sh_WideCharToMultiByte(u32 cp,u32 f,const u16*wc,int wcc,char*mb,int mbc,void*d,void*u){
  if(wcc<0){ wcc=0; while(wc[wcc]) wcc++; wcc++; } if(mbc==0) return wcc; int n=wcc<mbc?wcc:mbc; for(int i=0;i<n;i++) mb[i]=(char)wc[i]; return n; }
static int  MS sh_LCMapStringW(u32 l,u32 f,const u16*s,int sc,u16*d,int dc){ if(dc==0) return sc; int n=sc<dc?sc:dc; for(int i=0;i<n;i++) d[i]=s[i]; return n; }
static int  MS sh_GetStringTypeW(u32 t,const u16*s,int c,u16*out){ for(int i=0;i<c;i++) out[i]=0; return 1; }

// misc / version / cpu
static void MS sh_GetSystemInfo(void*p){ memset(p,0,64); u8*b=p; *(u32*)(b+0)=9; *(u32*)(b+4)=4096; }
static void MS sh_GetSystemTimeAsFileTime(u64*ft){ static u64 t=0x01d0000000000000ULL; *ft=(t+=100000); }
static u32  MS sh_GetTickCount(void){ static u32 t=1000; return (t+=5); }
static int  MS sh_QueryPerformanceCounter(u64*c){ static u64 t=0; *c=(t+=1000); return 1; }
static int  MS sh_IsDebuggerPresent(void){ return 0; }
static int  MS sh_IsProcessorFeaturePresent(u32 f){ return 1; }
static void* MS sh_EncodePointer(void*p){ return p; }
static void* MS sh_DecodePointer(void*p){ return p; }
static u64  MS sh_VerSetConditionMask(u64 m,u32 t,u8 c){ return m; }
static int  MS sh_VerifyVersionInfoA(void*vi,u32 tm,u64 cm){ return 1; }
static char g_cmd[]="loader"; static u16 g_cmdw[]={'l','o','a','d','e','r',0};
static char* MS sh_GetCommandLineA(void){ return g_cmd; }
static u16*  MS sh_GetCommandLineW(void){ return g_cmdw; }
static void MS sh_GetStartupInfoW(void*si){ memset(si,0,104); *(u32*)si=104; }
static u16 g_env[2]={0,0};
static u16* MS sh_GetEnvironmentStringsW(void){ return g_env; }
static int  MS sh_FreeEnvironmentStringsW(void*p){ return 1; }

// exception/unwind (only hit if the engine throws — hope not)
static void MS sh_RtlCaptureContext(void*ctx){ memset(ctx,0,1232); }
static void* MS sh_RtlLookupFunctionEntry(u64 pc,u64*base,void*hist){ if(base)*base=g_imagebase; return 0; }
static void* MS sh_RtlVirtualUnwind(u32 t,u64 b,u64 pc,void*fe,void*ctx,void**hd,u64*est,void*ctxp){ return 0; }
static void MS sh_RtlUnwindEx(void*a,void*b,void*c,void*d,void*e,void*f){ }
static void* MS sh_RtlPcToFileHeader(void*pc,void**base){ if(base)*base=(void*)g_image; return (void*)g_image; }
static void* MS sh_SetUnhandledExceptionFilter(void*f){ return 0; }
static u32  MS sh_UnhandledExceptionFilter(void*p){ return 1; }
static void MS sh_RaiseException(u32 code,u32 fl,u32 n,void*a){ fprintf(stderr,"[!] RaiseException code=%#x\n",code); }
static void MS sh_TerminateProcess(void*h,u32 c){ fprintf(stderr,"[!] TerminateProcess(%u)\n",c); }
static void MS sh_ExitProcess(u32 c){ fprintf(stderr,"[!] ExitProcess(%u)\n",c); }

#include "ma_bcrypt.h"

#include "ma_winapi.h"

static void register_shims(void){
  reg("RegOpenKeyExW", (void*)ma_RegOpenKeyExW);
  reg("RegCreateKeyExW", (void*)ma_RegCreateKeyExW);
  reg("RegQueryValueExW", (void*)ma_RegQueryValueExW);
  reg("RegCloseKey", (void*)ma_RegCloseKey);
  reg("CreateDirectoryW", (void*)ma_CreateDirectoryW);
  reg("FindFirstFileExW", (void*)ma_FindFirstFileExW);
  reg("FindNextFileW", (void*)ma_FindNextFileW);
  reg("GetFileAttributesExW", (void*)ma_GetFileAttributesExW);
  reg("GetFileSizeEx", (void*)ma_GetFileSizeEx);
  reg("ReadFile", (void*)ma_ReadFile);
  reg("SetEndOfFile", (void*)ma_SetEndOfFile);
  reg("GetLocalTime", (void*)ma_GetLocalTime);
  reg("GetTimeZoneInformation", (void*)ma_GetTimeZoneInformation);
  reg("CompareStringW", (void*)ma_CompareStringW);
  reg("ReadConsoleW", (void*)ma_ReadConsoleW);
  reg("SetEnvironmentVariableW", (void*)ma_SetEnvironmentVariableW);
  reg("BCryptOpenAlgorithmProvider", (void*)ma_BCryptOpenAlgorithmProvider);
  reg("BCryptGetProperty", (void*)ma_BCryptGetProperty);
  reg("BCryptCloseAlgorithmProvider", (void*)ma_BCryptCloseAlgorithmProvider);
  reg("BCryptCreateHash", (void*)ma_BCryptCreateHash);
  reg("BCryptHashData", (void*)ma_BCryptHashData);
  reg("BCryptFinishHash", (void*)ma_BCryptFinishHash);
  reg("BCryptDestroyHash", (void*)ma_BCryptDestroyHash);
#define R(n) reg(#n, (void*)sh_##n)
  R(SetLastError);R(GetLastError);R(GetProcessHeap);R(HeapAlloc);R(HeapFree);R(HeapReAlloc);
  R(HeapSize);R(HeapValidate);R(HeapQueryInformation);
  reg("InitializeCriticalSection",sh_InitCS);reg("InitializeCriticalSectionAndSpinCount",sh_InitCSSpin);
  reg("EnterCriticalSection",sh_EnterCS);reg("LeaveCriticalSection",sh_LeaveCS);reg("DeleteCriticalSection",sh_DeleteCS);
  reg("InitializeSListHead",sh_InitSList);reg("InterlockedFlushSList",sh_FlushSList);
  R(TlsAlloc);R(TlsFree);R(TlsGetValue);R(TlsSetValue);
  R(FlsAlloc);R(FlsFree);R(FlsGetValue);R(FlsSetValue);
  R(GetCurrentProcess);R(GetCurrentProcessId);R(GetCurrentThreadId);
  R(GetModuleHandleW);R(GetModuleHandleA);R(GetModuleHandleExW);R(GetModuleFileNameA);R(GetModuleFileNameW);
  R(LoadLibraryExW);R(FreeLibrary);R(GetProcAddress);
  R(GetStdHandle);R(SetStdHandle);R(GetFileType);R(GetConsoleMode);R(GetConsoleCP);R(GetConsoleOutputCP);
  R(WriteFile);R(WriteConsoleW);R(OutputDebugStringA);R(OutputDebugStringW);R(FlushFileBuffers);
  R(CreateFileW);R(SetFilePointerEx);R(CloseHandle);R(FindFirstFileExA);R(FindNextFileA);R(FindClose);R(GetSystemDirectoryA);
  R(CreateEventW);R(SetEvent);R(ResetEvent);R(WaitForSingleObject);R(WaitForSingleObjectEx);R(CreateThread);R(DeviceIoControl);
  R(GetACP);R(GetOEMCP);R(GetCPInfo);R(IsValidCodePage);R(MultiByteToWideChar);R(WideCharToMultiByte);R(LCMapStringW);R(GetStringTypeW);
  R(GetSystemInfo);R(GetSystemTimeAsFileTime);R(GetTickCount);R(QueryPerformanceCounter);R(IsDebuggerPresent);R(IsProcessorFeaturePresent);
  R(EncodePointer);R(DecodePointer);R(VerSetConditionMask);R(VerifyVersionInfoA);
  R(GetCommandLineA);R(GetCommandLineW);R(GetStartupInfoW);R(GetEnvironmentStringsW);R(FreeEnvironmentStringsW);
  R(RtlCaptureContext);R(RtlLookupFunctionEntry);R(RtlVirtualUnwind);R(RtlUnwindEx);R(RtlPcToFileHeader);
  R(SetUnhandledExceptionFilter);R(UnhandledExceptionFilter);R(RaiseException);R(TerminateProcess);R(ExitProcess);
#undef R
}

// ================= PE LOADER =================
static int load_pe(void){
  int fd=open(g_dllpath,O_RDONLY); if(fd<0){perror("open");return -1;}
  g_filelen=lseek(fd,0,SEEK_END); lseek(fd,0,SEEK_SET);
  g_file=malloc(g_filelen); read(fd,g_file,g_filelen); close(fd);

  u32 e=f32(0x3c);
  g_imagebase=f64(e+24+24);
  u32 sizeofimage=f32(e+24+56);
  u32 entry=f32(e+24+16);
  u16 nsec=f16(e+6);
  u16 optsize=f16(e+20);
  u64 sectbl=e+24+optsize;

  u32 hdrsize=f32(e+24+60); // SizeOfHeaders

  /* Prepare the fully-resolved image in a scratch buffer (writable, NOT
   * executable), then map it back from an anonymous FILE (memfd) with per-section
   * protections. This keeps code read+execute and data read+write, so no page is
   * ever writable AND executable at once — which lets the engine run under
   * fprintd's MemoryDenyWriteExecute=yes hardening (no systemd override needed).
   * The DLL loads at its preferred base 0x180000000, so no relocations are
   * required. */
  u8 *img=calloc(1,sizeofimage);
  if(!img){ perror("calloc"); return -1; }
  memcpy(img,g_file,hdrsize);
  for(int i=0;i<nsec;i++){
    u64 s=sectbl+i*40;
    u32 vaddr=f32(s+12), rawsize=f32(s+16), rawptr=f32(s+20);
    memcpy(img+vaddr, g_file+rawptr, rawsize);
  }

  /* resolve kernel32 imports into the IAT within the scratch buffer */
  u32 imprva=f32(e+24+112+8*1);
  for(u64 d=imprva;;d+=20){
    u32 orig=*(u32*)(img+d), namer=*(u32*)(img+d+12), fthunk=*(u32*)(img+d+16);
    if(namer==0) break;
    u64 rt=orig?orig:fthunk;
    for(int j=0;;j++){
      u64 ent=*(u64*)(img+rt+j*8);
      if(!ent) break;
      u64 *slot=(u64*)(img+fthunk+j*8);
      if(ent>>63){
        fprintf(stderr,"[loader] Unsupported ordinal import\n");
        free(img);
        return -1;
      } // by ordinal: none needed
      const char*fn=(char*)(img+(ent&0x7fffffff)+2);
      void*sh=find_shim(fn);
      if(!sh){
        fprintf(stderr,"[loader] MISSING shim: %s\n",fn);
        free(img);
        return -1;
      }
      *slot=(u64)sh;
    }
  }

  /* write the prepared image to an anonymous in-memory file */
  int mfd=memfd_create("ftengine",MFD_CLOEXEC);
  if(mfd<0){ perror("memfd_create"); free(img); return -1; }
  ssize_t wr=write(mfd,img,sizeofimage);
  free(img);
  if(wr!=(ssize_t)sizeofimage){ perror("write memfd"); close(mfd); return -1; }

  /* reserve the preferred base, then map each section from the file (W^X-safe) */
  void *m=mmap((void*)g_imagebase,sizeofimage,PROT_NONE,
               MAP_PRIVATE|MAP_ANONYMOUS|MAP_FIXED_NOREPLACE,-1,0);
  if(m==MAP_FAILED || m!=(void*)g_imagebase){
    fprintf(stderr,"[loader] reserve @%#lx failed (%p)\n",g_imagebase,m); close(mfd); return -1;
  }
  g_image=m;
  u32 hdrmap=(hdrsize+0xfff)&~0xfffu;
  if(mmap(g_image,hdrmap,PROT_READ,MAP_PRIVATE|MAP_FIXED,mfd,0)==MAP_FAILED){
    perror("[loader] map headers"); close(mfd); return -1;
  }
  for(int i=0;i<nsec;i++){
    u64 s=sectbl+i*40;
    u32 vaddr=f32(s+12), vsize=f32(s+8), rawsize=f32(s+16), chars=f32(s+36);
    u32 seglen=(vsize>rawsize?vsize:rawsize); seglen=(seglen+0xfff)&~0xfffu;
    if(vaddr+seglen>sizeofimage) seglen=sizeofimage-vaddr;
    if(!seglen) continue;
    int prot=PROT_READ;
    if(chars&0x20000000) prot|=PROT_EXEC;   // IMAGE_SCN_MEM_EXECUTE
    if(chars&0x80000000) prot|=PROT_WRITE;  // IMAGE_SCN_MEM_WRITE
    if(mmap(g_image+vaddr,seglen,prot,MAP_PRIVATE|MAP_FIXED,mfd,vaddr)==MAP_FAILED){
      perror("[loader] map section"); close(mfd); return -1;
    }
  }
  close(mfd);
  fprintf(stderr,"[loader] file-backed image at %#lx (no W+X), entry RVA %#x\n",g_imagebase,entry);

  // TLS setup (dir 9): copy template, wire teb->tls array
  u32 tlsrva=f32(e+24+112+8*9);
  if(tlsrva){
    u64 start=*(u64*)(g_image+tlsrva);
    u64 end=*(u64*)(g_image+tlsrva+8);
    u64 idxaddr=*(u64*)(g_image+tlsrva+16);
    u64 cbaddr=*(u64*)(g_image+tlsrva+24);
    u64 tlen=end-start;
    memset(g_tls_block,0,sizeof g_tls_block);
    if(tlen) memcpy(g_tls_block,(void*)start,tlen);
    g_tls_array[0]=g_tls_block;
    if(idxaddr) *(u32*)idxaddr=0;
    fprintf(stderr,"[loader] TLS template %lu bytes, callbacks@%#lx\n",tlen,cbaddr);
    // run TLS callbacks
    if(cbaddr){ for(u64*cb=(u64*)cbaddr; *cb; cb++){ void(MS *f)(void*,u32,void*)=(void*)*cb; f((void*)g_imagebase,DLL_PROCESS_ATTACH,0);} }
  }

  // fake TEB in %gs
  memset(g_teb,0,sizeof g_teb); memset(g_peb,0,sizeof g_peb);
  *(u64*)(g_teb+0x30)=(u64)g_teb;            // NtTib.Self
  *(u64*)(g_teb+0x08)=(u64)(g_teb+0x2000);   // StackBase (dummy)
  *(u64*)(g_teb+0x10)=(u64)g_teb;            // StackLimit
  *(u64*)(g_teb+0x58)=(u64)g_tls_array;      // ThreadLocalStoragePointer
  *(u64*)(g_teb+0x60)=(u64)g_peb;            // PEB
  if(set_gs(g_teb)!=0){ perror("arch_prctl SET_GS"); return -1; }
  fprintf(stderr,"[loader] TEB installed in %%gs\n");

  // run entry point (DllMain via CRT startup)
  int(MS *DllMain)(void*,u32,void*)=(void*)(g_image+entry);
  fprintf(stderr,"[loader] calling entry (DllMain) ...\n");
  int r=DllMain((void*)g_imagebase,DLL_PROCESS_ATTACH,0);
  fprintf(stderr,"[loader] DllMain returned %d\n",r);
  return r?0:-2;
}

// find an export by name
static void* get_export(const char*want){
  u32 e=f32(0x3c);
  u32 exprva=f32(e+24+112+8*0);
  u32 nnames=*(u32*)(g_image+exprva+24);
  u32 fns=*(u32*)(g_image+exprva+28);
  u32 names=*(u32*)(g_image+exprva+32);
  u32 ords=*(u32*)(g_image+exprva+36);
  for(u32 i=0;i<nnames;i++){
    u32 nrva=*(u32*)(g_image+names+i*4);
    if(!strcmp((char*)(g_image+nrva),want)){
      u16 ord=*(u16*)(g_image+ords+i*2);
      u32 frva=*(u32*)(g_image+fns+ord*4);
      return g_image+frva;
    }
  }
  return 0;
}


#include "ma_loader.h"

static int ma_loader_state = 0;
static char *ma_owned_path = NULL;

static _Thread_local unsigned long ma_saved_gs;
static _Thread_local int ma_gs_active;

int ma_loader_enter(void)
{
    if (ma_gs_active)
        return -1;

    if (syscall(SYS_arch_prctl,
                ARCH_GET_GS, &ma_saved_gs) != 0)
        return -1;

    if (set_gs(g_teb) != 0)
        return -1;

    ma_gs_active = 1;

    return 0;
}

int ma_loader_leave(void)
{
    if (!ma_gs_active)
        return -1;

    if (syscall(SYS_arch_prctl,
                ARCH_SET_GS, ma_saved_gs) != 0)
        return -1;

    ma_gs_active = 0;

    return 0;
}

int ma_loader_open(const char *dll_path)
{
    if (!dll_path || !*dll_path)
        return -1;

    if (ma_loader_state == 1)
        return strcmp(dll_path, ma_owned_path) == 0
            ? 0 : -1;

    if (ma_loader_state != 0)
        return -1;

    ma_owned_path = strdup(dll_path);

    if (!ma_owned_path)
        return -1;

    g_dllpath = ma_owned_path;

    ma_loader_state = -1;

    register_shims();

    if (ma_loader_enter() != 0)
        return -1;

    int result = load_pe();

    if (ma_loader_leave() != 0)
        return -1;

    if (result != 0)
        return -1;

    ma_loader_state = 1;

    return 0;
}

void *ma_loader_export(const char *name)
{
    if (ma_loader_state != 1 || !name)
        return NULL;

    return get_export(name);
}
