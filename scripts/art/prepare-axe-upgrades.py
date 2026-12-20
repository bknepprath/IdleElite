"""Extract generated component sprites and register rest poses without frame scaling."""
from collections import deque
from pathlib import Path
import json
import shutil
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCES = Path.home() / '.codex/generated_images/01a164b1-6a54-7012-a1b7-6b337aedb625'
PARTS_SOURCE = SOURCES / 'exec-f10fb8ee-48a3-4753-90d2-641cad9371e1.png'
HEADS_SOURCE = SOURCES / 'exec-dea0025d-8bae-4572-ab58-c5eaff407095.png'
REST_SOURCE = SOURCES / 'exec-dc3b469c-0dc3-42fd-8ae1-953275f3b8ad.png'
OUTPUT = ROOT / 'assets/content/woodcutting/groves/axe-parts'
MASTER = ROOT / 'output/imagegen/axe-upgrades-oct26'


def main_component_bounds(image):
    """Ignore isolated generated alpha specks when finding a crop/ground point."""
    alpha = image.getchannel('A')
    pixels = alpha.load()
    visited = set()
    largest = []
    for y in range(image.height):
        for x in range(image.width):
            if (x, y) in visited or pixels[x, y] < 128:
                continue
            queue = deque([(x, y)])
            visited.add((x, y))
            component = []
            while queue:
                px, py = queue.popleft()
                component.append((px, py))
                for nx, ny in [(px-1, py), (px+1, py), (px, py-1), (px, py+1)]:
                    if 0 <= nx < image.width and 0 <= ny < image.height and (nx, ny) not in visited and pixels[nx, ny] >= 128:
                        visited.add((nx, ny))
                        queue.append((nx, ny))
            if len(component) > len(largest):
                largest = component
    assert largest
    return (min(p[0] for p in largest), min(p[1] for p in largest),
            max(p[0] for p in largest)+1, max(p[1] for p in largest)+1)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    MASTER.mkdir(parents=True, exist_ok=True)
    for source in [PARTS_SOURCE, HEADS_SOURCE, REST_SOURCE]:
        shutil.copy2(source, MASTER / source.name)
    atlas = Image.open(PARTS_SOURCE).convert('RGBA')
    # Authored extraction regions follow the generated sheet's actual row spacing.
    rows = [0, 325, 620, 900, 1180, atlas.height]
    cols = [0, 280, 560, 840, atlas.width]
    crops = {}
    for row, kind in enumerate(['handle', 'head', 'grip', 'sharpening', 'gem']):
        for rank in range(4):
            cell = atlas.crop((cols[rank], rows[row], cols[rank+1], rows[row+1]))
            bounds = main_component_bounds(cell)
            bounds = (max(0,bounds[0]-2),max(0,bounds[1]-2),min(cell.width,bounds[2]+2),min(cell.height,bounds[3]+2))
            destination = OUTPUT if kind != 'sharpening' else MASTER / 'unused-edge-parts'
            destination.mkdir(parents=True, exist_ok=True)
            cell.crop(bounds).save(destination / f'{kind}-{rank}.png')
            crops[f'{kind}-{rank}'] = {'cell': [cols[rank], rows[row]], 'crop': list(bounds)}

    heads = Image.open(HEADS_SOURCE).convert('RGBA')
    for rank in range(4):
        cell = heads.crop((round(rank*heads.width/4),0,round((rank+1)*heads.width/4),heads.height))
        bounds = main_component_bounds(cell)
        cell.crop(bounds).save(OUTPUT / f'head-{rank}.png')

    rest = Image.open(REST_SOURCE).convert('RGBA')
    assert rest.size == (1536,1024)
    width = 512
    sheet = Image.new('RGBA', (640*6,640))
    registration = []
    # Supporting mitten centers, authored on the six original source cells.
    hands = [(326,310),(327,310),(326,310),(326,282),(326,282),(326,282)]
    for frame in range(6):
        col, row = frame % 3, frame // 3
        cell = rest.crop((col*width,row*512,(col+1)*width,(row+1)*512))
        bounds = main_component_bounds(cell)
        # Position only: the front sole is fixed at (416,600). No image resizing.
        alpha = cell.getchannel('A')
        # Authored front-boot region excludes the planted axe head beside it.
        ground = max(y for y in range(430,512) for x in range(230,310) if alpha.getpixel((x,y)) > 200)
        front = [x for x in range(260,330) if any(alpha.getpixel((x,y)) > 200 for y in range(ground-3,ground+1))]
        foot_x = round((min(front)+max(front))*.5)
        offset = (416-foot_x,600-ground)
        sheet.alpha_composite(cell,(frame*640+offset[0],offset[1]))
        registration.append({'frame':frame,'source_bounds':bounds,'translation':offset,
                             'hand':[hands[frame][0]+offset[0],hands[frame][1]+offset[1]]})
    sheet.save(OUTPUT.parent / 'rest-grounded.png')
    metadata = {'parts_source':str(PARTS_SOURCE),'heads_source':str(HEADS_SOURCE),'rest_source':str(REST_SOURCE),
                'component_crops':crops,'rest_registration':registration,
                'rest_frame_scale':1,'rest_canvas':[640,640],'ground_anchor':[320,600]}
    (MASTER/'provenance.json').write_text(json.dumps(metadata,indent=2)+'\n')
    print(json.dumps(registration))


if __name__ == '__main__':
    main()
