#!/usr/bin/env python3
"""Runs ninja under a deadline and stops it cleanly so the next round can resume.
Usage: ninja_timed.py <deadline, epoch seconds> <command...>
Exit: 0 finished, 75 deadline reached, anything else is a build failure."""
import signal, subprocess, sys, time
deadline, command = float(sys.argv[1]), sys.argv[2:]
p = subprocess.Popen(command)
try:
    sys.exit(p.wait(timeout=max(1, deadline - time.time())))
except subprocess.TimeoutExpired:
    p.send_signal(signal.SIGINT)  # ninja deletes half-written outputs and flushes its log.
    try: p.wait(timeout=120)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
    sys.exit(75)
