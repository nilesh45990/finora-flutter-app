import 'package:flutter/material.dart';

/// Shared corner-radius tokens for the whole app.
///
/// Change [cardValue] to update every card and card-like surface that uses
/// the Hisabniti design system.
abstract final class AppRadii {
  static const double compactValue = 8;
  static const double controlValue = 10;
  static const double cardValue = 12;
  static const double sheetValue = 24;
  static const double pagePanelValue = 24;
  static const double pagePanelWideValue = 32;
  static const double pillValue = 999;
  static const double messageTailValue = 4;

  static const Radius compactRadius = Radius.circular(compactValue);
  static const Radius controlRadius = Radius.circular(controlValue);
  static const Radius cardRadius = Radius.circular(cardValue);
  static const Radius sheetRadius = Radius.circular(sheetValue);
  static const Radius pagePanelRadius = Radius.circular(pagePanelValue);
  static const Radius messageTailRadius = Radius.circular(messageTailValue);

  static const BorderRadius compact = BorderRadius.all(compactRadius);
  static const BorderRadius control = BorderRadius.all(controlRadius);
  static const BorderRadius card = BorderRadius.all(cardRadius);
  static const BorderRadius sheet = BorderRadius.vertical(top: sheetRadius);
  static const BorderRadius pagePanel = BorderRadius.all(pagePanelRadius);
  static const BorderRadius pill = BorderRadius.all(Radius.circular(pillValue));
}
