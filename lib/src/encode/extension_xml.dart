// SPDX-License-Identifier: BSD-3-Clause
import 'package:xml/xml.dart';

import '../models.dart';
import 'document_builder.dart';

/// Extension subtrees are written as compact text rather than through the
/// builder. The xml package builds and prints a tree by recursion, so a
/// deeply nested extension would overflow the call stack, and pretty
/// printing would indent every level, which makes the output grow with the
/// square of the depth.
///
/// [writeExtensionNode] leaves a placeholder in the builder and keeps the
/// subtree's text; [serializeDocument] prints the document and puts each
/// subtree in place of its placeholder.
final Expando<List<String>> _fragments = Expando();

const String _placeholderTarget = 'activity-files-extension';
final RegExp _placeholder = RegExp('<\\?$_placeholderTarget (\\d+)\\?>');

/// Adds [node] and everything below it at the builder's current position.
/// [prefixRemap] replaces namespace prefixes on the way out.
void writeExtensionNode(
  DocumentBuilder builder,
  GpxExtensionNode node, {
  Map<String, String> prefixRemap = const {},
}) {
  final fragments = _fragments[builder] ??= <String>[];
  builder.processing(_placeholderTarget, '${fragments.length}');
  fragments.add(extensionNodeToXml(node, prefixRemap: prefixRemap));
}

/// The builder's document, pretty printed, with every extension subtree in
/// place.
String serializeDocument(DocumentBuilder builder) {
  final text = builder.buildDocument().toXmlString(pretty: true, indent: '  ');
  final fragments = _fragments[builder];
  if (fragments == null || fragments.isEmpty) return text;
  _fragments[builder] = null;
  return text.replaceAllMapped(
    _placeholder,
    (match) => fragments[int.parse(match[1]!)],
  );
}

/// Calls [visit] on [root] and every node below it, parents first.
void forEachExtensionNode(
  GpxExtensionNode root,
  void Function(GpxExtensionNode node) visit,
) {
  final pending = <GpxExtensionNode>[root];
  while (pending.isNotEmpty) {
    final node = pending.removeLast();
    visit(node);
    for (var i = node.children.length - 1; i >= 0; i--) {
      pending.add(node.children[i]);
    }
  }
}

/// [root] as compact XML text, without indentation.
String extensionNodeToXml(
  GpxExtensionNode root, {
  Map<String, String> prefixRemap = const {},
}) {
  final out = StringBuffer();
  final open = <(String, Iterator<GpxExtensionNode>)>[];

  void start(GpxExtensionNode node) {
    final prefix = prefixRemap[node.namespacePrefix] ?? node.namespacePrefix;
    final name = prefix != null ? '$prefix:${node.name}' : node.name;
    out
      ..write('<')
      ..write(name);
    for (final MapEntry(:key, :value) in node.attributes.entries) {
      out
        ..write(' ')
        ..write(key)
        ..write('=')
        ..write(
          defaultEntityMapping.encodeAttributeValueWithQuotes(
            value,
            XmlAttributeType.DOUBLE_QUOTE,
          ),
        );
    }
    final value = node.value;
    if (value == null && node.children.isEmpty) {
      out.write('/>');
      return;
    }
    out.write('>');
    if (value != null) out.write(defaultEntityMapping.encodeText(value));
    open.add((name, node.children.iterator));
  }

  start(root);
  while (open.isNotEmpty) {
    final (name, children) = open.last;
    if (children.moveNext()) {
      start(children.current);
      continue;
    }
    open.removeLast();
    out
      ..write('</')
      ..write(name)
      ..write('>');
  }
  return out.toString();
}
