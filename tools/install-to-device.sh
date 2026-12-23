#!/bin/bash
set -e

adb push busybox parted /sbin
adb shell chmod +x /sbin/busybox /sbin/parted