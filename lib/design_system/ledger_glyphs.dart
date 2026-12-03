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

  static const tag = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 4),
      GlyphVertex(12, 4),
      GlyphVertex(21, 13, 2),
      GlyphVertex(13, 21, 2),
      GlyphVertex(4, 12),
    ], closed: true),
    GlyphCircle(8.5, 8.5, 1),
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

  static const home = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 11),
      GlyphVertex(12, 4),
      GlyphVertex(20, 11),
    ]),
    GlyphPolyline([
      GlyphVertex(6, 10),
      GlyphVertex(6, 20),
      GlyphVertex(18, 20),
      GlyphVertex(18, 10),
    ]),
    GlyphPolyline([
      GlyphVertex(10, 20),
      GlyphVertex(10, 14),
      GlyphVertex(14, 14),
      GlyphVertex(14, 20),
    ]),
  ]);

  static const phone = Glyph([
    GlyphBox(7, 3.5, 17, 20.5, 2.5),
    GlyphPolyline([GlyphVertex(11, 17.5), GlyphVertex(13, 17.5)]),
  ]);

  static const health = Glyph([
    GlyphBox(4, 6, 20, 20, 3),
    GlyphPolyline([
      GlyphVertex(9, 6),
      GlyphVertex(9, 4),
      GlyphVertex(15, 4),
      GlyphVertex(15, 6),
    ]),
    GlyphPolyline([GlyphVertex(12, 10), GlyphVertex(12, 16)]),
    GlyphPolyline([GlyphVertex(9, 13), GlyphVertex(15, 13)]),
  ]);

  static const leisure = Glyph([
    GlyphBox(4, 7, 20, 17, 4),
    GlyphPolyline([GlyphVertex(9, 10), GlyphVertex(9, 14)]),
    GlyphPolyline([GlyphVertex(7, 12), GlyphVertex(11, 12)]),
    GlyphCircle(15.5, 12, 0.9, solid: true),
  ]);

  static const gift = Glyph([
    GlyphBox(4.5, 8, 19.5, 20, 2),
    GlyphPolyline([GlyphVertex(5, 12), GlyphVertex(19, 12)]),
    GlyphPolyline([GlyphVertex(12, 8), GlyphVertex(12, 20)]),
    GlyphPolyline([
      GlyphVertex(12, 8),
      GlyphVertex(7, 7, 1.5),
      GlyphVertex(7, 4, 2),
      GlyphVertex(10, 5, 1.5),
      GlyphVertex(12, 8),
      GlyphVertex(14, 5, 1.5),
      GlyphVertex(17, 4, 2),
      GlyphVertex(17, 7, 1.5),
      GlyphVertex(12, 8),
    ]),
  ]);

  static const travel = Glyph([
    GlyphBox(5, 7, 19, 20, 2),
    GlyphPolyline([
      GlyphVertex(10, 7),
      GlyphVertex(10, 4),
      GlyphVertex(14, 4),
      GlyphVertex(14, 7),
    ]),
    GlyphPolyline([GlyphVertex(9, 10), GlyphVertex(9, 17)]),
    GlyphPolyline([GlyphVertex(15, 10), GlyphVertex(15, 17)]),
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

  static const eye = Glyph([
    GlyphPolyline([
      GlyphVertex(3, 12),
      GlyphVertex(7, 8, 2),
      GlyphVertex(12, 6, 2),
      GlyphVertex(17, 8, 2),
      GlyphVertex(21, 12),
      GlyphVertex(17, 16, 2),
      GlyphVertex(12, 18, 2),
      GlyphVertex(7, 16, 2),
    ], closed: true),
    GlyphCircle(12, 12, 2.4),
  ]);

  static const hide = Glyph([
    GlyphPolyline([
      GlyphVertex(3, 12),
      GlyphVertex(7, 8, 2),
      GlyphVertex(12, 6, 2),
      GlyphVertex(17, 8, 2),
      GlyphVertex(21, 12),
      GlyphVertex(17, 16, 2),
      GlyphVertex(12, 18, 2),
      GlyphVertex(7, 16, 2),
    ], closed: true),
    GlyphPolyline([GlyphVertex(4, 4), GlyphVertex(20, 20)]),
  ]);

  static const glass = Glyph([
    GlyphBox(3.5, 7, 20.5, 17, 5),
    GlyphPolyline([GlyphVertex(7, 13), GlyphVertex(12, 9)]),
  ]);
  static const target = Glyph([
    GlyphCircle(12, 12, 8),
    GlyphCircle(12, 12, 4),
    GlyphCircle(12, 12, .9, solid: true),
  ]);

  static const transfer = Glyph([
    GlyphPolyline([GlyphVertex(4, 8), GlyphVertex(20, 8), GlyphVertex(16, 4)]),
    GlyphPolyline([
      GlyphVertex(20, 16),
      GlyphVertex(4, 16),
      GlyphVertex(8, 20),
    ]),
  ]);

  static const inbox = Glyph([
    GlyphPolyline([
      GlyphVertex(3, 13),
      GlyphVertex(6, 5),
      GlyphVertex(18, 5),
      GlyphVertex(21, 13),
      GlyphVertex(21, 19, 2),
      GlyphVertex(3, 19, 2),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(4, 13),
      GlyphVertex(9, 13),
      GlyphVertex(10, 15),
      GlyphVertex(14, 15),
      GlyphVertex(15, 13),
      GlyphVertex(20, 13),
    ]),
  ]);

  static const archive = Glyph([
    GlyphBox(4, 4, 20, 8, 1.5),
    GlyphPolyline([
      GlyphVertex(5, 8),
      GlyphVertex(5, 20, 2),
      GlyphVertex(19, 20, 2),
      GlyphVertex(19, 8),
    ]),
    GlyphPolyline([GlyphVertex(10, 12), GlyphVertex(14, 12)]),
  ]);

  static const copy = Glyph([
    GlyphBox(8, 8, 20, 21, 2),
    GlyphPolyline([
      GlyphVertex(4, 16),
      GlyphVertex(4, 4, 2),
      GlyphVertex(16, 4),
    ]),
  ]);

  static const cloud = Glyph([
    GlyphPolyline([
      GlyphVertex(7, 18, 3),
      GlyphVertex(3, 15, 3),
      GlyphVertex(6, 11, 3),
      GlyphVertex(8, 11),
      GlyphVertex(10, 6, 4),
      GlyphVertex(15, 6, 4),
      GlyphVertex(17, 10),
      GlyphVertex(21, 11, 3),
      GlyphVertex(21, 16, 2),
      GlyphVertex(18, 18, 2),
    ], closed: true),
  ]);

  static const info = Glyph([
    GlyphCircle(12, 12, 8),
    GlyphCircle(12, 8, 1, solid: true),
    GlyphPolyline([GlyphVertex(12, 11), GlyphVertex(12, 16)]),
  ]);

  static const cash = Glyph([
    GlyphBox(3, 6, 21, 18, 2),
    GlyphCircle(12, 12, 2.6),
    GlyphCircle(6, 12, .6, solid: true),
    GlyphCircle(18, 12, .6, solid: true),
  ]);
  static const filter = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 5),
      GlyphVertex(20, 5),
      GlyphVertex(14, 12),
      GlyphVertex(14, 19),
      GlyphVertex(10, 17),
      GlyphVertex(10, 12),
    ], closed: true),
  ]);

  static const creditCard = Glyph([
    GlyphBox(3.5, 6, 20.5, 18, 2.5),
    GlyphPolyline([GlyphVertex(4, 10), GlyphVertex(20, 10)]),
    GlyphPolyline([GlyphVertex(7, 14), GlyphVertex(10, 14)]),
    GlyphCircle(17, 14, .8, solid: true),
  ]);

  static const chat = Glyph([
    GlyphPolyline([
      GlyphVertex(3.5, 13),
      GlyphVertex(3.5, 7, 3),
      GlyphVertex(7, 4, 3),
      GlyphVertex(16, 4, 3),
      GlyphVertex(20.5, 8, 3),
      GlyphVertex(20.5, 13, 3),
      GlyphVertex(16, 16, 3),
      GlyphVertex(9, 16),
      GlyphVertex(5, 19),
      GlyphVertex(5, 15),
    ], closed: true),
    GlyphCircle(9, 10, .8, solid: true),
    GlyphCircle(15, 10, .8, solid: true),
  ]);
  static const edit = Glyph([
    GlyphPolyline([
      GlyphVertex(5, 19),
      GlyphVertex(6, 14),
      GlyphVertex(15, 5),
      GlyphVertex(19, 9),
      GlyphVertex(10, 18),
      GlyphVertex(5, 19),
    ]),
    GlyphPolyline([GlyphVertex(13, 7), GlyphVertex(17, 11)]),
  ]);
}
