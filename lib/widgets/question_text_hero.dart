import 'package:material_ui/material_ui.dart';

/// Hero flight for the question text which blends the source text style into
/// the destination text style instead of switching abruptly.
///
/// Both heroes must have a [Text] as their direct child. Setting this on the
/// list card is sufficient: Flutter falls back to the source hero's builder
/// when the destination has none, which covers the push to the detail page.
Widget questionTextFlight(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromContext,
  BuildContext toContext,
) {
  final Text from = (fromContext.widget as Hero).child as Text;
  final Text to = (toContext.widget as Hero).child as Text;
  final TextStyle fromStyle = DefaultTextStyle.of(
    fromContext,
  ).style.merge(from.style);
  final TextStyle toStyle = DefaultTextStyle.of(
    toContext,
  ).style.merge(to.style);

  // The animation runs from 0 to 1 on push and from 1 to 0 on pop.
  final bool isPush = direction == HeroFlightDirection.push;
  final TextStyleTween style = TextStyleTween(
    begin: isPush ? fromStyle : toStyle,
    end: isPush ? toStyle : fromStyle,
  );

  return AnimatedBuilder(
    animation: animation,
    builder: (context, _) => Text(to.data!, style: style.evaluate(animation)),
  );
}
