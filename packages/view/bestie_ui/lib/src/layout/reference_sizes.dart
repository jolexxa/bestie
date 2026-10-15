import 'package:nocterm/nocterm.dart';

// The design canvas's columns. S and M sit exactly on their breakpoints, the
// tightest case of each class; L and XL are roomier M boards, not classes.

const Size referenceXs = Size(48, 20);
const Size referenceS = Size(80, 24);
const Size referenceM = Size(120, 30);
const Size referenceL = Size(170, 48);
const Size referenceXl = Size(240, 64);

/// Terminal.app's smallest window.
const Size referenceTiny = Size(20, 5);
