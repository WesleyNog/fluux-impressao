# Desenha os ícones da bandeja (pronto, atenção, parado) e o do app, com a paleta do Fluux.
#   python3 -I app/tool/icones.py app/assets/icones   (precisa do Pillow)

import sys
from PIL import Image, ImageDraw

destino = sys.argv[1]
S = 512
estados = {
    'pronto':  ('#0B5D7A', '#FFFFFF', '#0B5D7A'),
    'atencao': ('#FF8C42', '#0B2A36', '#FF8C42'),
    'parado':  ('#7C8B8E', '#FFFFFF', '#7C8B8E'),
}

def desenhar(fundo, papel, linha):
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([16, 16, S - 16, S - 16], radius=120, fill=fundo)
    # O cupom: papel com o pé serrilhado e três linhas de texto.
    x0, x1, y0, y1 = 140, S - 140, 92, S - 120
    d.rectangle([x0, y0, x1, y1], fill=papel)
    dente = (x1 - x0) / 5
    pontos = [(x0, y1)]
    for i in range(5):
        pontos += [(x0 + dente * i + dente / 2, y1 + 46), (x0 + dente * (i + 1), y1)]
    d.polygon(pontos + [(x1, y1 - 1), (x0, y1 - 1)], fill=papel)
    for i, largura in enumerate([1.0, 0.72, 0.86]):
        y = y0 + 70 + i * 78
        d.rounded_rectangle([x0 + 42, y, x0 + 42 + (x1 - x0 - 84) * largura, y + 34], radius=17, fill=linha)
    return img

for nome, (fundo, papel, linha) in estados.items():
    img = desenhar(fundo, papel, linha)
    img.resize((64, 64), Image.LANCZOS).save(f'{destino}/bandeja-{nome}.png')
    img.save(f'{destino}/bandeja-{nome}.ico', sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (48, 48), (64, 64)])
    if nome == 'pronto':
        img.save(f'{destino}/app.ico', sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
        img.resize((1024, 1024), Image.LANCZOS).save(f'{destino}/app-1024.png')
print('ok')
