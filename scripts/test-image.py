#!/usr/bin/env python3
# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (C) 2026 Tomas Vafek (FT105 contributions)
"""Deterministic, non-biometric regression tests for the production ma_image API.

Run as an ordinary user: python3 scripts/test-image.py
The Python model preserves current integer semantics, not an independently
validated biometric algorithm. No USB, engine, fprintd or real images are used.
"""
import ctypes as C
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
from datetime import datetime, timezone

W, N, OUT, RAW, CAL = 88, 7832, 7744, 12690, 9896
U8, U16 = C.c_uint8, C.c_uint16
ROOT = Path(__file__).resolve().parent.parent
FILES = ('src/ma_image.c', 'src/ma_image.h', 'src/ma_sensor.h')


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def trunc(a, b):
    return (abs(a) // b) * (-1 if a < 0 else 1)


def signed(a, bits):
    return (a + (1 << (bits - 1))) % (1 << bits) - (1 << (bits - 1))


def model(cur, ref, shifted_mask=False):
    """Independent Python arithmetic model of the documented baseline."""
    threshold = trunc(sum(a-b for a,b in zip(cur[:W],ref[:W])), W) + 64
    pix = []
    for a,b in zip(cur[W:], ref[W:]):
        a,b = 1024-a,1024-b
        q = 0 if min(a,b) <= 0 else trunc(signed((b-a)*2097152,32),a*b)
        pix.append(signed(min(q,32767),16))
    sums = [sum(pix[x::W]) for x in range(W)]
    smooth = sums[:]
    for _ in range(3):
        smooth = [(smooth[0]+smooth[1])//2] + [
            (smooth[x-1]+2*smooth[x]+smooth[x+1])//4 for x in range(1,W-1)
        ] + [(smooth[-2]+smooth[-1])//2]
    correction = [trunc(a-b,W) for a,b in zip(sums,smooth)]
    pix = [signed(min(v-correction[i%W],32767),16) for i,v in enumerate(pix)]
    stats = []
    for by in range(11):
        for bx in range(11):
            idx = [y*W+x for y in range(by*8,by*8+8) for x in range(bx*8,bx*8+8)]
            values = [pix[i] for i in idx]
            avg = sum(values)//64
            dev = sum(abs(v-avg) for v in values)//32
            offset = W if shifted_mask else 0
            masked = sum(cur[i+offset]-ref[i+offset] for i in idx) <= threshold*64
            stats.append((avg-dev,avg+dev,masked))
    valid = [stats[y*11+x] for y in range(1,8) for x in range(1,8)
             if not any(stats[(y+dy)*11+x+dx][2] for dy in (-1,0,1) for dx in (-1,0,1))]
    if not valid:
        return bytes(OUT)
    lo,hi = min(a[0] for a in valid),max(a[1] for a in valid)
    if hi <= lo:
        return bytes(OUT)
    return bytes(max(0,min(255,trunc(signed((v-lo)*65536,32),hi-lo)//256)) for v in pix)


def raw_fixture(values):
    data = bytearray([0xA5])*RAW
    for y in range(89):
        for x in range(44):
            a,b = values[y*W+2*x:y*W+2*x+2]
            pos = 147+y*141+x*3
            data[pos:pos+3] = bytes((a>>4,b>>4,((a&15)<<4)|(b&15)))
    return data


def reference_fixture(values):
    data = bytearray([0xA5])*CAL
    data[0] = 0x58
    for i in range(0,N,4):
        group = values[i:i+4]
        pos = 100+i//4*5
        data[pos:pos+5] = bytes([v&255 for v in group]+[sum((v>>8)<<(2*j) for j,v in enumerate(group))])
    # This is a decoder fixture, not a valid complete calibration packet.
    return data


def vector(values):
    return (U16*N)(*values)


def api(path):
    lib = C.CDLL(str(path))
    p8,p16 = C.POINTER(U8),C.POINTER(U16)
    for name,args in {
        'ma_image_decode': [p8,C.c_size_t,p16,C.c_size_t],
        'ma_image_decode_reference': [p8,C.c_size_t,p16,C.c_size_t],
        'ma_image_detect': [p16,p16,C.c_size_t,C.POINTER(C.c_int),C.POINTER(C.c_uint)],
        'ma_image_metric': [p16,C.c_size_t],
        'ma_image_process': [p16,p16,C.c_size_t,p8,C.c_size_t],
    }.items():
        f=getattr(lib,name)
        f.argtypes=args
        f.restype=C.c_int
    return lib


def run_tests(lib):
    results=[]
    def case(name,fn):
        try:
            fn()
        except Exception as exc:
            results.append({'name':name,'status':'FAIL','detail':str(exc)})
            print(f'{name}: FAIL ({exc})',flush=True)
        else:
            results.append({'name':name,'status':'PASS'})
            print(f'{name}: PASS',flush=True)

    raw_values=[(i*257+i//W*19)%4096 for i in range(N)]
    ref_values=[(i*73+i//W*11)%1024 for i in range(N)]
    raw_values[:4]=[0,4095,0xABC,0x123]
    raw_values[-2:]=[4095,0]
    ref_values[:4]=[0,1023,0x155,0x2AA]
    ref_values[-4:]=[1023,0,256,768]
    for name,fn,values,data in (
        ('raw',lib.ma_image_decode,raw_values,raw_fixture(raw_values)),
        ('reference',lib.ma_image_decode_reference,ref_values,reference_fixture(ref_values)),
    ):
        src=(U8*len(data)).from_buffer_copy(data)
        def decode():
            dst=(U16*(N+1))(*([0xCAFE]*(N+1)))
            require(fn(src,len(data),dst,N)==0,'valid decode rejected')
            require(list(dst[:N])==values,'decoded pixels differ')
            require(dst[N]==0xCAFE,'output guard changed')
        case(name+'-all-pixels',decode)
        def reject():
            for ptr,n,cap in [(None,len(data),N),(src,len(data)-1,N),(src,len(data)+1,N),(src,len(data),N-1)]:
                dst=(U16*(N+1))(*([0xCAFE]*(N+1)))
                require(fn(ptr,n,dst,cap)==-1,'invalid arguments accepted')
                require(all(v==0xCAFE for v in dst),'rejected input modified output')
            require(fn(src,len(data),None,N)==-1,'null output accepted')
        case(name+'-invalid-arguments',reject)
    def bad_marker():
        data=reference_fixture(ref_values); data[0]=0
        src=(U8*CAL).from_buffer_copy(data)
        dst=(U16*N)(*([12345]*N))
        require(lib.ma_image_decode_reference(src,CAL,dst,N)==-1,'bad marker accepted')
        require(all(v==12345 for v in dst),'invalid marker modified output')
    case('reference-chip-marker',bad_marker)

    ref=[300]*N
    ref_c=vector(ref)
    for count,delta,baseline in [(0,65,0),(2013,65,0),(2014,65,0),(OUT,64,0),(OUT,65,0),(2014,76,11),(2014,53,-12)]:
        def detect():
            cur=[300+baseline]*W+[300+delta]*count+[300]*(OUT-count)
            c=vector(cur); t=C.c_int(); k=C.c_uint()
            limit=baseline+64
            expected=sum(v-300>limit for v in cur[W:])
            rc=lib.ma_image_detect(c,ref_c,N,C.byref(t),C.byref(k))
            require((rc,t.value,k.value)==(int(expected>=2014),limit,expected),'detection result differs')
            require(lib.ma_image_detect(c,ref_c,N,None,None)==rc,'optional outputs changed result')
        case(f'detect-{count}-{delta}-{baseline}',detect)
    def invalid_detect():
        c=vector(ref); c[-1]=4096
        for a,b,n in [(None,ref_c,N),(ref_c,None,N),(ref_c,ref_c,N-1),(c,ref_c,N),(ref_c,c,N)]:
            t=C.c_int(-999); k=C.c_uint(99999)
            require(lib.ma_image_detect(a,b,n,C.byref(t),C.byref(k))==-1,'invalid detect accepted')
            require((t.value,k.value)==(-999,99999),'invalid detect modified outputs')
    case('detect-invalid-arguments',invalid_detect)

    for v in [0,300,4095]:
        case(f'metric-uniform-{v}',lambda v=v:require(lib.ma_image_metric(vector([v]*N),N)==80*(16777216//(16383-v)),'metric differs'))
    def metric_region():
        c=[4095]*N
        for y in range(5,85):
            for x in range(4,84): c[y*W+x]=300
        require(lib.ma_image_metric(vector(c),N)==80*(16777216//16083),'metric crop differs')
    case('metric-region',metric_region)
    def invalid_metric():
        c=vector(ref); c[-1]=4096
        require(all(lib.ma_image_metric(a,n)==-1 for a,n in [(None,N),(ref_c,N-1),(c,N)]),'invalid metric accepted')
    case('metric-invalid-arguments',invalid_metric)

    # Non-biometric mathematical patterns; not acquired fingerprint images.
    patterns=[('uniform',ref[:],ref[:]),
              ('stripes',[300]*W+[450+(i%W)*3+(i//W%7)*17 for i in range(OUT)],ref[:]),
              ('signed-wrap',[300]*W+[1023 if i%7==0 else 450+(i*29)%400 for i in range(OUT)],ref[:]),
              ('saturation',[300]*W+[4095 if i%9==0 else 500+(i*37)%300 for i in range(OUT)],ref[:])]
    # A row-aligned mask boundary with an intentionally offset-sensitive pattern.
    mask_cur=[300]*W+[300+(65+((i%W)*7+i//W*13)%180) if ((i//W)//8)%3!=2 else 300+((i%W)*3)%110 for i in range(OUT)]
    patterns.append(('mask-boundary',mask_cur,ref[:]))
    # Additional deterministic block-edge cases; verify the fixture can distinguish
    # the current mask indexing from a tempting but incompatible +88 correction.
    for shift in range(1,9):
        c=[300]*W+[300+(45+(i%W*11+i//W*7)%180 if (i//W+shift)%24<16 else (i%W*5)%80) for i in range(OUT)]
        if len(set(model(c,ref)))>1 and model(c,ref)!=model(c,ref,True):
            patterns.append(('mask-offset-sensitive',c,ref[:]))
            break
    case('fixture-mask-discriminates',lambda:require(any(model(c,r)!=model(c,r,True) for _,c,r in patterns),'no fixture distinguishes mask offset'))
    case('fixture-nonuniform',lambda:require(sum(len(set(model(c,r)))>1 for _,c,r in patterns)>=2,'insufficient nonuniform fixtures'))
    for name,c,r in patterns:
        def process():
            expected=model(c,r)
            a,b=vector(c),vector(r)
            dst=(U8*(OUT+1))(*([0xA5]*(OUT+1)))
            require(lib.ma_image_process(a,b,N,dst,OUT)==0,'valid process rejected')
            require(bytes(dst[:OUT])==expected,'processed output differs from arithmetic model')
            require(dst[OUT]==0xA5,'output guard changed')
            require(list(a)==c and list(b)==r,'input modified')
        case('process-'+name,process)
    def invalid_process():
        c=vector(ref); c[-1]=4096
        for a,b,n,cap in [(None,ref_c,N,OUT),(ref_c,None,N,OUT),(ref_c,ref_c,N-1,OUT),(ref_c,ref_c,N,OUT-1),(c,ref_c,N,OUT),(ref_c,c,N,OUT)]:
            dst=(U8*(OUT+1))(*([0xA5]*(OUT+1)))
            require(lib.ma_image_process(a,b,n,dst,cap)==-1,'invalid process accepted')
            require(all(v==0xA5 for v in dst),'invalid process modified output')
        require(lib.ma_image_process(ref_c,ref_c,N,None,OUT)==-1,'null output accepted')
    case('process-invalid-arguments',invalid_process)
    return results


def main():
    if os.geteuid()==0:
        raise SystemExit('ERROR: Do not run image tests as root.')
    before={f:digest(ROOT/f) for f in FILES}
    build=ROOT/'build'; build.mkdir(exist_ok=True)
    work=Path(tempfile.mkdtemp(prefix='image-tests.',dir=build))
    print('===== FT105 SYNTHETIC IMAGE REGRESSION =====',flush=True)
    compiler=subprocess.check_output(['gcc','--version'],text=True).splitlines()[0]
    report={'schema_version':1,'scope':'synthetic ma_image API only','timestamp_utc':datetime.now(timezone.utc).isoformat(),'source_sha256':before,'test_sha256':digest(Path(__file__)),'compiler':compiler,'profiles':[]}
    for opt in ('-O0','-O2'):
        print(f'=== {opt} ===',flush=True)
        with tempfile.TemporaryDirectory(prefix='compile.',dir=work) as tmp:
            path=Path(tmp)/'image.so'
            args=['gcc','-std=c11',opt,'-Wall','-Wextra','-Werror','-shared','-fPIC',str(ROOT/FILES[0]),'-o',str(path)]
            subprocess.run(args,check=True,timeout=60)
            results=run_tests(api(path))
        report['profiles'].append({'optimization':opt,'cases':results})
    after={f:digest(ROOT/f) for f in FILES}
    report['source_unchanged']=before==after
    results=[x for p in report['profiles'] for x in p['cases']]
    passed=sum(x['status']=='PASS' for x in results)
    ok=passed==len(results) and report['source_unchanged']
    report.update(passed=passed,total=len(results),status='PASS' if ok else 'FAIL')
    path=work/'report.json'
    path.write_text(json.dumps(report,indent=2)+'\n')
    print(f'Cases: {passed}/{len(results)} PASS')
    print(f'Source unchanged: {"YES" if before==after else "NO"}')
    print(f'Report: {path.relative_to(ROOT)}')
    print(f'SHA256: {digest(path)}')
    print(f'Result: {report["status"]}')
    return 0 if ok else 1


if __name__=='__main__':
    raise SystemExit(main())
