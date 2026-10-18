import 'package:bestie_ui/src/theme/ambient_effect.dart';
import 'package:bestie_ui/src/theme/app_theme.dart';
import 'package:bestie_ui/src/theme/theme_seed.dart';
import 'package:nocterm/nocterm.dart';

final AppThemeData jellyBean = AppThemeData.derive(
  const ThemeSeed(
    name: 'Jelly Bean',
    ground: Color(0x10101E),
    ink: Color(0xE6E7F0),
    accent: Color(0xAC70FF),
    info: Color(0x00C1E5),
    success: Color(0x00CC5A),
    warning: Color(0xECA300),
    danger: Color(0xFF948D),
    special: Color(0xFF8BD0),
  ),
);

final AppThemeData hotCocoa = AppThemeData.derive(
  const ThemeSeed(
    name: 'Hot Cocoa',
    ground: Color(0x1E130C),
    ink: Color(0xEDE7E2),
    accent: Color(0xFF9954),
    info: Color(0x58BBFA),
    success: Color(0x20C7AF),
    warning: Color(0xDCAB35),
    danger: Color(0xFF9495),
    special: Color(0xF993BC),
  ),
);

final AppThemeData chalkboard = AppThemeData.derive(
  const ThemeSeed(
    name: 'Chalkboard',
    ground: Color(0x0A3123),
    ink: Color(0xEFEEE5),
    accent: Color(0xF99AD0),
    info: Color(0x62C3EE),
    success: Color(0x2ACFA8),
    warning: Color(0xEEAC44),
    danger: Color(0xFF9E95),
    special: Color(0xC1ACFF),
  ),
);

final AppThemeData pasture = AppThemeData.derive(
  const ThemeSeed(
    name: 'Pasture',
    ground: Color(0x0C170D),
    ink: Color(0xE3EAE4),
    accent: Color(0x7CC462),
    info: Color(0x58BBFA),
    success: Color(0x20C7AF),
    warning: Color(0xF59F3C),
    danger: Color(0xFF9586),
    special: Color(0xCAB150),
    ambient: AmbientEffect.wind,
  ),
);

final AppThemeData snowglobe = AppThemeData.derive(
  const ThemeSeed(
    name: 'Snowglobe',
    ground: Color(0x08162A),
    ink: Color(0xE1E9F5),
    accent: Color(0xEE98C9),
    info: Color(0x5ABDF2),
    success: Color(0x31C8A8),
    warning: Color(0xE8A628),
    danger: Color(0xFF958C),
    special: Color(0x55C2CD),
    ambient: AmbientEffect.snow,
  ),
);

final AppThemeData neo = AppThemeData.derive(
  const ThemeSeed(
    name: 'Neo',
    ground: Color(0x000B02),
    ink: Color(0x9FFEE0),
    accent: Color(0x00F736),
    info: Color(0x00C4C4),
    success: Color(0x00C7A4),
    warning: Color(0xD3AD00),
    danger: Color(0xFF9289),
    special: Color(0x93C01E),
    ambient: AmbientEffect.matrixRain,
    lift: false,
    temperature: 1.5,
    shadowHue: 140,
    highlightHue: 185,
  ),
);

final AppThemeData floppyDrive = AppThemeData.derive(
  const ThemeSeed(
    name: 'Floppy Drive',
    ground: Color(0x0A2688),
    ink: Color(0xEBF2FE),
    accent: Color(0xE6DA37),
    info: Color(0x16D0D8),
    success: Color(0x77D163),
    warning: Color(0xFFAA3E),
    danger: Color(0xFFA4A0),
    special: Color(0xFF98F7),
  ),
);

final AppThemeData deepSea = AppThemeData.derive(
  const ThemeSeed(
    name: 'Deep Sea',
    ground: Color(0x02161B),
    ink: Color(0xDFEAED),
    accent: Color(0x2AC5C5),
    info: Color(0x6BB9F8),
    success: Color(0x0BC8A5),
    warning: Color(0xE7A627),
    danger: Color(0xFF9586),
    special: Color(0xBCA5FF),
  ),
);

final AppThemeData santa = AppThemeData.derive(
  const ThemeSeed(
    name: 'Santa',
    ground: Color(0x1F0E0F),
    ink: Color(0xF1E5E6),
    accent: Color(0xF84A4A),
    info: Color(0x58BBFA),
    success: Color(0x1AC8A1),
    warning: Color(0xD8AD34),
    danger: Color(0xFF9858),
    special: Color(0x6AC66F),
    ambient: AmbientEffect.snow,
    selectionRole: ThemeRole.special,
  ),
);

final AppThemeData dusk = AppThemeData.derive(
  const ThemeSeed(
    name: 'Dusk',
    ground: Color(0x1D1423),
    ink: Color(0xEBE7EF),
    accent: Color(0xF29F6B),
    info: Color(0x59BCFB),
    success: Color(0x0FC9A6),
    warning: Color(0xE8A728),
    danger: Color(0xFF9687),
    special: Color(0xC3A3FD),
  ),
);

final AppThemeData matchaLatte = AppThemeData.derive(
  const ThemeSeed(
    name: 'Matcha Latte',
    ground: Color(0xEBF4CE),
    ink: Color(0x292A24),
    accent: Color(0x316C00),
    info: Color(0x0062A2),
    success: Color(0x006C5A),
    warning: Color(0x8D5100),
    danger: Color(0xAC3031),
    special: Color(0x993A7F),
  ),
);

final AppThemeData newspaper = AppThemeData.derive(
  const ThemeSeed(
    name: 'Newspaper',
    ground: Color(0xF3F1ED),
    ink: Color(0x2E2D2C),
    accent: Color(0x596374),
    info: Color(0x376593),
    success: Color(0x256F3B),
    warning: Color(0x8A5600),
    danger: Color(0xAE342E),
    special: Color(0x82517E),
    grayscale: true,
    temperature: 0,
  ),
);

final AppThemeData lavenderField = AppThemeData.derive(
  const ThemeSeed(
    name: 'Lavender Field',
    ground: Color(0xF3EEFD),
    ink: Color(0x2C2A2F),
    accent: Color(0x7744BB),
    info: Color(0x00649F),
    success: Color(0x006D56),
    warning: Color(0x875600),
    danger: Color(0xAC322A),
    special: Color(0xA03871),
  ),
);

final AppThemeData seafoam = AppThemeData.derive(
  const ThemeSeed(
    name: 'Seafoam',
    ground: Color(0xE4F6F1),
    ink: Color(0x2B302F),
    accent: Color(0x006F62),
    info: Color(0x006995),
    success: Color(0x007058),
    warning: Color(0x8A5800),
    danger: Color(0xAF352D),
    special: Color(0x3961AD),
  ),
);

final AppThemeData doubleBubble = AppThemeData.derive(
  const ThemeSeed(
    name: 'Double Bubble',
    ground: Color(0xFEDEEC),
    ink: Color(0x000000),
    accent: Color(0x990056),
    info: Color(0x005684),
    success: Color(0x005F31),
    warning: Color(0x7F4200),
    danger: Color(0x9F0008),
    special: Color(0x7619B6),
  ),
);

final AppThemeData oatMilk = AppThemeData.derive(
  const ThemeSeed(
    name: 'Oat Milk',
    ground: Color(0xF8F0E4),
    ink: Color(0x2F2C29),
    accent: Color(0x9F461F),
    info: Color(0x0065A0),
    success: Color(0x006E56),
    warning: Color(0x885700),
    danger: Color(0xB12B3F),
    special: Color(0x854E80),
  ),
);

final AppThemeData peachCobbler = AppThemeData.derive(
  const ThemeSeed(
    name: 'Peach Cobbler',
    ground: Color(0xFCDCC7),
    ink: Color(0x18120F),
    accent: Color(0x00516F),
    info: Color(0x2D498E),
    success: Color(0x005738),
    warning: Color(0x6E4200),
    danger: Color(0x91121B),
    special: Color(0x772A7D),
  ),
);

final AppThemeData cloudNine = AppThemeData.derive(
  const ThemeSeed(
    name: 'Cloud Nine',
    ground: Color(0xEAF4FC),
    ink: Color(0x2D3133),
    accent: Color(0x0064B3),
    info: Color(0x006C84),
    success: Color(0x007058),
    warning: Color(0x8B5900),
    danger: Color(0xB0362E),
    special: Color(0x6C52B5),
  ),
);
