"""Stream deterministic, image-only exam fixtures. No school or user files."""
from pathlib import Path
from random import Random
from zlib import compress


def generate(folder: Path, count=4, pages=24):
    folder.mkdir()
    for exam in range(count):
        with (folder / f"Exam {exam+1}.pdf").open("xb") as file:
            offsets = []

            def obj(b):
                offsets.append(file.tell())
                file.write(f"{len(offsets)} 0 obj\n".encode() + b + b"\nendobj\n")

            def stream(payload, fields=b""):
                obj(b"<< " + fields + b" /Length " + str(len(payload)).encode() +
                    b" >>\nstream\n" + payload + b"\nendstream")

            file.write(b"%PDF-1.4\n%\xff\xfd\xf7\xfe\n")
            obj(b"<< /Type /Catalog /Pages 2 0 R >>")
            refs = " ".join(f"{3+i*3} 0 R" for i in range(pages))
            obj(f"<< /Type /Pages /Kids [{refs}] /Count {pages} >>".encode())
            width, height = 1530, 1980
            noise = bytes(244+i%8 for i in range(256))
            random = Random(exam+72)
            for i in range(pages):
                k = i*3 + 3
                obj((f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
                     f"/Contents {k+1} 0 R /Resources << /XObject << /I {k+2} 0 R >> >> >>").encode())
                stream(b"q 612 0 0 792 0 0 cm /I Do Q")
                img = bytearray(random.randbytes(width*height).translate(noise))
                for row in range(40):
                    y = row*45+80
                    x = 120
                    while x < width-280:
                        length = random.randrange(26,152)
                        for yy in range(y,y+random.randrange(6,14)):
                            off = yy*width+x
                            img[off:off+length] = b"\x22"*length
                        x += length+20
                stream(compress(img,1),(f"/Type /XObject /Subtype /Image /Width {width} /Height {height} "
                        "/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /FlateDecode").encode())
            end=file.tell()
            file.write(f"xref\n0 {len(offsets)+1}\n0000000000 65535 f \n".encode())
            for pos in offsets:
                file.write(f"{pos:010} 00000 n \n".encode())
            file.write((f"trailer\n<< /Size {len(offsets)+1} /Root 1 0 R >>\n"
                        f"startxref\n{end}\n%%EOF\n").encode())
