import 'package:best_text/best_text.dart';
import 'package:nocterm/nocterm.dart';

/// The first editor render object in the tree.
RenderEditor findRenderEditor() {
  RenderEditor? found;
  void visit(Element element) {
    if (element.renderObject case final RenderEditor render) found ??= render;
    element.visitChildren(visit);
  }

  visit(NoctermTestBinding.instance.rootElement!);
  return found!;
}
