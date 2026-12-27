// The main menu needs no scrolling in any language that draws with the Latin faces (ID-1144, ID-1158). Chinese, whose
// line is taller, is main_menu_fit_chinese_test.dart.
import 'package:cfg_pia_wg/app_language.dart';

import '../menu_fit.dart';

/// Roboto and Roboto Mono on a phone: 1900 up and 500 down in 2048.
void main() => menuFitTests([for (final c in kAppLanguages.keys) if (!c.startsWith('zh')) c], ascender: 928, descender: 244);
