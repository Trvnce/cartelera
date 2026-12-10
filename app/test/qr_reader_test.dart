// El lector de QR propio: el que busca el código cuando el del móvil no responde.

import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:cartelera/data/qr_reader.dart';
import 'package:cartelera/data/ticket_ocr.dart';
import 'package:cartelera/data/ticket_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// Pinta un QR en la imagen, con su esquina en ([x], [y]) y módulos de [module] px.
void _qr(img.Image page, String data, int x, int y, int module) {
  final cells = Barcode.qrCode().make(data, width: 1000, height: 1000).whereType<BarcodeBar>().where((b) => b.black);
  final size = cells.map((b) => b.width).reduce((a, b) => a < b ? a : b);
  for (final b in cells) {
    img.fillRect(
      page,
      x1: x + (b.left / size * module).round(),
      y1: y + (b.top / size * module).round(),
      x2: x + ((b.left + b.width) / size * module).round() - 1,
      y2: y + ((b.top + b.height) / size * module).round() - 1,
      color: img.ColorRgb8(0, 0, 0),
    );
  }
}

void main() {
  test('una página con dos entradas: lee los dos QR, de arriba abajo', () {
    final page = img.Image(width: 1200, height: 1700)..clear(img.ColorRgb8(255, 255, 255));
    _qr(page, '1000000000000002', 60, 900, 6);
    _qr(page, '1000000000000001', 60, 1250, 6);
    img.drawString(page, 'FILA: 15 BUTACA: 8', font: img.arial24, x: 300, y: 950, color: img.ColorRgb8(0, 0, 0));
    expect([for (final c in findQrInImage(page)) c.value], ['1000000000000002', '1000000000000001']);
    expect(findQrInFile(Uint8List.fromList([1, 2, 3])), isEmpty);
  });

  test('si el lector del móvil no responde, el código de una captura se lee igual', () async {
    final old = TicketOcr.scan;
    addTearDown(() => TicketOcr.scan = old);
    TicketOcr.scan = (_) async => null;
    final shot = img.Image(width: 600, height: 900)..clear(img.ColorRgb8(255, 255, 255));
    _qr(shot, '12ABCD', 150, 300, 12);
    final png = img.encodePng(shot);
    final read = await readTicketImage(png, 'captura.png', DateTime(2026, 12, 9));
    expect(read?.codes.single.value, '12ABCD');
    expect(await scanTicketCodes(png, 'captura.png'), const [TicketCode('12ABCD')]);

    // Y si el del móvil lee el texto pero no ve el código, se juntan las dos lecturas.
    TicketOcr.scan = (_) async => const ImageScan(lines: [ScanLine('SALA 07'), ScanLine('16:00')]);
    final both = await readTicketImage(png, 'captura.png', DateTime(2026, 12, 9));
    expect(both?.room, 'Sala 7');
    expect(both?.codes.single.value, '12ABCD');
  });
}
