// Arranque sin tirones: lo que se recuerda para no repetir trabajo da lo mismo que antes.
import 'package:cartelera/data/model.dart';
import 'package:cartelera/ui/filters/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normTitle recordado da lo mismo cada vez', () {
    for (var i = 0; i < 3; i++) {
      expect(normTitle('Ámbar: la PELÍCULA (V.O.S.E.)'), 'ambar la pelicula v o s e');
      expect(normTitle('  Niño   y  Ñandú  '), 'nino y nandu');
      expect(normTitle(''), '');
    }
  });

  test('isEventTitle recordado da lo mismo cada vez', () {
    for (var i = 0; i < 3; i++) {
      expect(isEventTitle('Cortometrajes + coloquio'), isTrue);
      expect(isEventTitle('Vértigo'), isFalse);
    }
  });
}
