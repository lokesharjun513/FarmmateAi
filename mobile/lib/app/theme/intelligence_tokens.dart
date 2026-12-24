import 'package:flutter/material.dart';

extension IntelligenceTheme on BuildContext {
  IntelligenceTokens get intelligence =>
      IntelligenceTokens(Theme.of(this).brightness == Brightness.dark);
}

class IntelligenceTokens {
  const IntelligenceTokens(this.dark);
  final bool dark;
  static const forest = Color(0xff102d25);
  static const green = Color(0xff248363);
  static const mint = Color(0xff72d9ae);
  static const glow = Color(0xffd9f5e6);
  static const gold = Color(0xffc6a45d);
  Color get background =>
      dark ? const Color(0xff0b1915) : const Color(0xfff6f8f6);
  Color get surface => dark ? const Color(0xff142b22) : Colors.white;
  Color get elevated => dark ? const Color(0xff1b352a) : Colors.white;
  Color get text => dark ? const Color(0xffe2f3e9) : const Color(0xff172d24);
  Color get secondary =>
      dark ? const Color(0xff8da99a) : const Color(0xff6c7f74);
  Color get accent => dark ? const Color(0xff8ce3b7) : green;
  Color get border => dark ? const Color(0xff294638) : const Color(0xffdce7df);
  Color get tint => dark ? elevated : glow;
  Color get caption => Color.lerp(secondary, text, dark ? .05 : .24)!;
}
