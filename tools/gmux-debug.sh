#!/bin/sh
# Read standard and diagnostic gmux LPC registers through Linux /dev/port.
# Run as root: sudo sh ./gmux-debug.sh

python3 - <<'PY'
import os, sys, datetime

try:
    f=os.open('/dev/port',os.O_RDONLY)
except OSError as e:
    print('ERROR: cannot open /dev/port:', e)
    print('Run with sudo/root on Linux.')
    sys.exit(1)

def rb(a):
    os.lseek(f,a,0)
    return os.read(f,1)[0]

def rd(a):
    return sum(rb(a+i)<<(8*i) for i in range(4))

print('gmux debug readout', datetime.datetime.now().isoformat(timespec='seconds'))
print('max_brightness = %-10s %s' % (rd(0x770), hex(rd(0x770))))
print('brightness     = %-10s %s' % (rd(0x774), hex(rd(0x774))))
print('int_enable     = %02x' % rb(0x714))
print('int_status     = %02x' % rb(0x716))
print('write_count    =', rd(0x780))
print('commit_count   =', rd(0x784))
print('candidate      = %-10s %s' % (rd(0x788), hex(rd(0x788))))
print('committed      = %-10s %s' % (rd(0x78c), hex(rd(0x78c))))
print('last_write     = off %02x data %02x bitmap %02x intstatus %02x' % (rb(0x790),rb(0x791),rb(0x792),rb(0x793)))
print('commit_history =', ' '.join('%u:%u/%x' % (i, rd(0x7a0+4*i), rd(0x7a0+4*i)) for i in range(8)))
os.close(f)
PY
