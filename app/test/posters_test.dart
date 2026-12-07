import 'package:cartelera/data/posters.dart';
import 'package:cartelera/data/sources/source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page = 'https://cine.es/peliculas/una/';

  test('el cartel vertical de la ficha, aunque cargue en diferido', () {
    final doc = parseHtml('''
      <meta property="og:image" content="https://cine.es/banner-1920x600.jpg">
      <img src="/logo-circulo.svg" width="135" height="135">
      <img src="data:image/svg+xml;base64,AAA" data-src="/up/afiche-scaled.jpg" width="1792" height="2560">
      <img data-src="/up/still-1024x576.jpg" width="1024" height="576">''');
    final img = pagePoster(doc, page)!;
    expect(img.url, 'https://cine.es/up/afiche-scaled.jpg');
    expect(img.portrait, isTrue);
  });

  test('sin cartel, la og:image como imagen apaisada; solo logos, nada', () {
    final wide = pagePoster(parseHtml('<meta property="og:image" content="/fotos/1.jpg"><img src="/a.jpg" width="960" height="540">'), page)!;
    expect(wide.url, 'https://cine.es/fotos/1.jpg');
    expect(wide.portrait, isFalse);
    expect(pagePoster(parseHtml('<meta property="og:image" content="/logo.png">'), page), isNull);
  });

  test('un nombre de cartel cuenta como vertical', () {
    final img = pagePoster(parseHtml('<img src="/img/tt123-es-pos.webp">'), page)!;
    expect(img.portrait, isTrue);
  });

  test('la caché recuerda si era vertical', () {
    final back = PageImage.decode(const PageImage('https://x/a.jpg', portrait: true).encode())!;
    expect(back.portrait, isTrue);
    expect(back.url, 'https://x/a.jpg');
    expect(PageImage.decode('https://x/b.jpg')!.portrait, isFalse);
  });
}
