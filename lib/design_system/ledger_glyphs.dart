import 'package:prism_ui/icons/glyph.dart';

abstract final class LedgerGlyphs {
  static const book = Glyph([
    GlyphBox(5, 3.5, 19, 20.5, 3),
    GlyphPolyline([
      GlyphVertex(9, 5),
      GlyphVertex(9, 19),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(12, 9),
      GlyphVertex(16, 9),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(12, 13),
      GlyphVertex(15, 13),
    ], role: GlyphRole.detail),
  ]);

  static const chart = Glyph([
    GlyphPolyline([GlyphVertex(4, 20), GlyphVertex(20, 20)]),
    GlyphPolyline([GlyphVertex(7, 16), GlyphVertex(7, 11)]),
    GlyphPolyline([GlyphVertex(12, 16), GlyphVertex(12, 5)]),
    GlyphPolyline([GlyphVertex(17, 16), GlyphVertex(17, 8)]),
  ]);

  static const wallet = Glyph([
    GlyphBox(3.5, 6, 20.5, 19, 3),
    GlyphPolyline([
      GlyphVertex(6, 10),
      GlyphVertex(18, 10),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(7, 15),
      GlyphVertex(11, 15),
    ], role: GlyphRole.detail),
  ]);

  static const person = Glyph([
    GlyphCircle(12, 8, 3.3),
    GlyphPolyline([
      GlyphVertex(5, 20),
      GlyphVertex(5, 17, 2),
      GlyphVertex(8, 14, 2),
      GlyphVertex(16, 14, 2),
      GlyphVertex(19, 17, 2),
      GlyphVertex(19, 20),
    ]),
  ]);

  static const add = Glyph([
    GlyphPolyline([GlyphVertex(12, 5.5), GlyphVertex(12, 18.5)]),
    GlyphPolyline([GlyphVertex(5.5, 12), GlyphVertex(18.5, 12)]),
  ]);

  static const calendar = Glyph([
    GlyphBox(4, 5.5, 20, 20.5, 3),
    GlyphPolyline([GlyphVertex(4.5, 10), GlyphVertex(19.5, 10)]),
    GlyphPolyline([GlyphVertex(8.5, 3.5), GlyphVertex(8.5, 7.5)]),
    GlyphPolyline([GlyphVertex(15.5, 3.5), GlyphVertex(15.5, 7.5)]),
  ]);

  static const coffee = Glyph([
    GlyphPolyline([
      GlyphVertex(5, 7),
      GlyphVertex(16, 7),
      GlyphVertex(15, 16, 2),
      GlyphVertex(12, 18, 2),
      GlyphVertex(9, 18, 2),
      GlyphVertex(6, 16, 2),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(16, 8),
      GlyphVertex(20, 9, 2),
      GlyphVertex(19, 12, 1),
      GlyphVertex(16, 13),
    ]),
    GlyphPolyline([GlyphVertex(4, 21), GlyphVertex(20, 21)]),
  ]);

  static const transit = Glyph([
    GlyphBox(5.5, 3.5, 18.5, 18, 3),
    GlyphPolyline([GlyphVertex(6, 11.5), GlyphVertex(18, 11.5)]),
    GlyphPolyline([GlyphVertex(8, 18), GlyphVertex(6.5, 20.5)]),
    GlyphPolyline([GlyphVertex(16, 18), GlyphVertex(17.5, 20.5)]),
    GlyphCircle(9, 15, 0.7, solid: true),
    GlyphCircle(15, 15, 0.7, solid: true),
  ]);

  static const bag = Glyph([
    GlyphBox(5, 8, 19, 21, 3),
    GlyphPolyline([
      GlyphVertex(9, 10),
      GlyphVertex(9, 5, 2),
      GlyphVertex(15, 5, 2),
      GlyphVertex(15, 10),
    ]),
  ]);

  static const income = Glyph([
    GlyphPolyline([GlyphVertex(17, 7), GlyphVertex(7, 17), GlyphVertex(7, 10)]),
    GlyphPolyline([GlyphVertex(7, 17), GlyphVertex(14, 17)]),
  ]);

  static const delete = Glyph([
    GlyphPolyline([
      GlyphVertex(3, 12),
      GlyphVertex(9, 6, 1),
      GlyphVertex(20, 6, 2),
      GlyphVertex(20, 18, 2),
      GlyphVertex(9, 18, 1),
    ], closed: true),
    GlyphPolyline([GlyphVertex(11, 9), GlyphVertex(16, 15)]),
    GlyphPolyline([GlyphVertex(16, 9), GlyphVertex(11, 15)]),
  ]);

  static const glass = Glyph([
    GlyphBox(3.5, 7, 20.5, 17, 5),
    GlyphPolyline([GlyphVertex(7, 13), GlyphVertex(12, 9)]),
  ]);
}
