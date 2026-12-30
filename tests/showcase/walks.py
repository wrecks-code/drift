from pathlib import Path

WALKS = Path("walks")
PHOTOS = Path("photos")


def title(walk):
    return walk.stem.replace("-", " ").capitalize()


for walk in sorted(WALKS.glob("*.md")):
    print(f"{title(walk):<20} {walk}")

print(len(list(PHOTOS.glob("*.jpg"))), "photos")
