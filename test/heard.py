"""Did sound really reach the sound card? Counts the 10 ms blocks that are loud."""
import array
import sys

raw = open(sys.argv[1], "rb").read()
pcm = array.array("h", raw[: len(raw) // 2 * 2])
loud = sum(max(map(abs, pcm[i : i + 240])) > 500 for i in range(0, len(pcm) - 240, 240)) / 100
print(f"{len(pcm) / 24000:.1f} s recorded, {loud:.2f} s of it is speech")
sys.exit(0 if loud > float((sys.argv + ["0.8"])[2]) else "no speech was heard")
