// The main menu needs no scrolling in Chinese, whose line is 1.448 times its size on a phone (ID-1144, ID-1158).
import '../menu_fit.dart';

/// Noto Sans CJK on a phone: 1160 up and 288 down in 1000.
void main() => menuFitTests(['zh', 'zh_Hant'], ascender: 1160, descender: 288);
