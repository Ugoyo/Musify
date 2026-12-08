import subprocess, os, sys, math
from PIL import Image, ImageDraw, ImageFont
root = sys.argv[1]
albums = [
  ("Tailnet Trio", "Night Packets", (40,60,140), [("Handshake", [0,4,7,12]), ("Latency Waltz", [0,3,7,10]), ("MagicDNS", [0,5,9,12])]),
  ("Lidarr Lane", "Indexed Skies", (150,60,40), [("Monitored", [0,7,4,9]), ("Release Profile", [0,2,4,7]), ("Root Folder", [0,4,9,7])]),
]
for artist, album, color, tracks in albums:
    d = os.path.join(root, artist, album); os.makedirs(d, exist_ok=True)
    img = Image.new("RGB", (600,600), color); dr = ImageDraw.Draw(img)
    for i in range(12):
        r = 280 - i*22; c = tuple(min(255, v + i*12) for v in color)
        dr.ellipse([300-r,300-r,300+r,300+r], outline=c, width=6)
    try: f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 46)
    except Exception: f = ImageFont.load_default()
    dr.text((300,520), album, fill="white", font=f, anchor="mm")
    img.save(os.path.join(d, "cover.jpg"), quality=90)
    for n, (title, steps) in enumerate(tracks, 1):
        base = 220 * (2 ** (n/12))
        # arpeggio: each note 0.25s, loop 40s, with soft envelope
        expr = "+".join(
            f"0.18*sin(2*PI*{base*2**(s/12):.2f}*t)*between(mod(t,{0.25*len(steps)}),{0.25*k},{0.25*(k+1)})*(1-mod(t,0.25)*3)"
            for k, s in enumerate(steps))
        expr += f"+0.12*sin(2*PI*{base/2:.2f}*t)"
        out = os.path.join(d, f"{n:02d} - {title}.mp3")
        subprocess.run(["ffmpeg","-y","-loglevel","error","-f","lavfi","-i",f"aevalsrc='{expr}':s=44100:d=40",
          "-ac","2","-b:a","192k","-metadata",f"title={title}","-metadata",f"artist={artist}",
          "-metadata",f"album_artist={artist}","-metadata",f"album={album}","-metadata",f"track={n}/{len(tracks)}",
          "-metadata","date=2026","-metadata","genre=Electronic","-metadata","copyright=CC0 - generated for Musify tests",out], check=True)
print("ok")
