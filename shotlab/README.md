# Shot Lab

A small iPhone app that records how a putt, a practice stroke, marking the ball
and picking it out of the hole move and sound, so that Strokes Gained might one
day spot them by itself. Version 1 only records.

Each recording is a folder with `about.json` (what it was, each go's start and
end), `motion.csv` (100 a second), `sound.m4a`, `height.csv` and, outside,
`gps.csv`. Every time is in seconds from the start of the recording.

Recordings stay on the phone until they're shared. **Never add them to this
project: it is public.**

Build it with "10 - Build Shot Lab" under Actions; `install.sh` puts it on the phone.
