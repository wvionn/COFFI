import 'package:flutter/material.dart';

/// Isolates keyboard bottom-inset updates so heavy modal sheet children do not
/// rebuild on every IME animation frame.
class KeyboardInsetPadding extends StatelessWidget {
  final Widget child;

  const KeyboardInsetPadding({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: child,
    );
  }
}
