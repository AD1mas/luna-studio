import 'package:material_ui/material_ui.dart';

/// Central color tokens for Luna Studio's interface and semantic states.
abstract final class LunaPalette {
  static const white = Color(0xffffffff);
  static const whiteMuted = Color(0xb3ffffff);
  static const ink = Color(0xff121119);
  static const panel = Color(0xff201e2b);
  static const lavender = Color(0xffcfb2ff);
  static const mint = Color(0xff92e1ce);
  static const muted = Color(0xffb1acbf);

  static const lightBackground = Color(0xfff4f2fa);
  static const lightSurface = white;
  static const darkText = Color(0xfff6f3ff);
  static const lightText = Color(0xff211a30);
  static const darkSecondary = Color(0xffc4bfd3);
  static const lightSecondary = Color(0xff5a526c);
  static const lightLavender = Color(0xff58339a);
  static const lightMint = Color(0xff006454);
  static const darkBorder = Color(0xff564d69);
  static const lightBorder = Color(0xffc8bfd9);
  static const darkWash = Color(0xff39304e);
  static const lightWash = Color(0xffede6fb);

  static const darkError = Color(0xffd995a0);
  static const lightError = Color(0xffa94f61);
  static const darkErrorContainer = Color(0xff38252f);
  static const lightErrorContainer = Color(0xfff6e7eb);
  static const warning = Color(0xffc89b62);

  static const tooltipBackground = Color(0xff302740);
  static const tooltipBorder = Color(0xff796a95);

  // Decorative artwork tokens also live here rather than in individual painters.
  static const sunsetCoral = Color(0xffffab99);
  static const twilight = Color(0xff302452);
  static const moonlight = Color(0xffffefd8);
  static const ridge = Color(0xff895e97);
  static const artOverlay = Color(0xff211d34);
  static const artOverlayMid = Color(0xe626213b);
  static const artOverlaySoft = Color(0x55211d34);
  static const orbitStart = Color(0xff302347);
  static const orbitEnd = Color(0xff130f22);
  static const orbitViolet = Color(0xff9572d6);
  static const orbitSpark = Color(0xffffdfb3);
  static const orbitHighlight = Color(0xfffff3f1);
  static const orbitGlow = Color(0xffa577fa);

  // Music workspace and fretboard semantic colors.
  static const trackPercussion = Color(0xffd49b68);
  static const trackBass = Color(0xff7ea9d8);
  static const trackChords = Color(0xff8fbf9c);
  static const trackMelody = Color(0xffbd9bd8);
  static const trackOther = Color(0xff85818c);
  static const playhead = warning;

  static const fretboard = Color(0xff28252d);
  static const fretCell = Color(0xff302c35);
  static const fretZero = Color(0xff39333f);
  static const fretRoot = Color(0xffa6d6bd);
  static const fretNote = Color(0xffe5c18d);
  static const fretText = Color(0xff25212b);
  static const fretMuted = Color(0xff77727d);

  static const storyPeach = Color(0xffffc0a3);
  static const syncBannerDark = Color(0xff192e30);
  static const syncBannerLight = Color(0xffdaf1ec);
  static const modalScrim = Color(0x88121119);
}
