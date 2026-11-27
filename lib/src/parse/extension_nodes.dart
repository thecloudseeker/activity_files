// SPDX-License-Identifier: BSD-3-Clause
import 'package:xml/xml.dart';

import '../models.dart';

const String _xmlNamespaceUri = 'http://www.w3.org/XML/1998/namespace';

/// The child elements of [extensionsElement] as extension nodes.
List<GpxExtensionNode> extensionNodesFromChildren(
  XmlElement extensionsElement,
) => [
  for (final child in extensionsElement.childElements)
    extensionNodeFromXml(child),
];

/// [element] and everything below it as an extension node.
///
/// Built bottom up with an explicit stack, so nesting depth costs heap
/// rather than call stack and a deeply nested file cannot overflow it.
/// Namespaces are resolved on the way down from the declarations in scope,
/// so each lookup costs the same at any depth.
GpxExtensionNode extensionNodeFromXml(XmlElement element) {
  final scope = _NamespaceScope.above(element);
  final stack = <_PendingNode>[_PendingNode(element, scope)];
  GpxExtensionNode? root;
  while (stack.isNotEmpty) {
    final top = stack.last;
    if (top.childElements.moveNext()) {
      stack.add(_PendingNode(top.childElements.current, scope));
      continue;
    }
    stack.removeLast();
    scope.leave(top.declared);
    final node = top.build();
    if (stack.isEmpty) {
      root = node;
    } else {
      stack.last.children.add(node);
    }
  }
  return root!;
}

/// The namespace declarations in scope, one stack per prefix (`''` for the
/// default namespace), innermost last.
class _NamespaceScope {
  _NamespaceScope.above(XmlElement element) {
    // Declarations outside the subtree, innermost first, so the nearest one
    // for a prefix is the one kept.
    final outer = <String, String>{};
    for (var node = element.parent; node != null; node = node.parent) {
      if (node is! XmlElement) continue;
      for (final attribute in node.attributes) {
        final key = _declaredPrefix(attribute);
        if (key != null) outer.putIfAbsent(key, () => attribute.value);
      }
    }
    for (final MapEntry(:key, :value) in outer.entries) {
      _bindings[key] = [value];
    }
  }

  final Map<String, List<String>> _bindings = {};

  /// Adds the declarations on [element] and returns their prefixes.
  List<String> enter(XmlElement element) {
    List<String>? declared;
    for (final attribute in element.attributes) {
      final key = _declaredPrefix(attribute);
      if (key == null) continue;
      (_bindings[key] ??= []).add(attribute.value);
      (declared ??= []).add(key);
    }
    return declared ?? const [];
  }

  void leave(List<String> declared) {
    for (final key in declared) {
      _bindings[key]!.removeLast();
    }
  }

  /// The namespace URI for [prefix], or null when none is declared. The
  /// `xml` prefix is bound by the XML specification, and an empty
  /// declaration (`xmlns=""`) means no namespace.
  String? resolve(String? prefix) {
    if (prefix == 'xml') return _xmlNamespaceUri;
    final uris = _bindings[prefix ?? ''];
    final uri = (uris == null || uris.isEmpty) ? null : uris.last;
    return (uri == null || uri.isEmpty) ? null : uri;
  }

  /// The prefix [attribute] declares (`''` for the default namespace), or
  /// null when it is not a namespace declaration.
  static String? _declaredPrefix(XmlAttribute attribute) {
    final name = attribute.name;
    if (name.prefix == 'xmlns') return name.local;
    if ((name.prefix == null || name.prefix!.isEmpty) &&
        name.local == 'xmlns') {
      return '';
    }
    return null;
  }
}

class _PendingNode {
  _PendingNode(this.element, _NamespaceScope scope)
    : childElements = element.childElements.iterator,
      declared = scope.enter(element) {
    namespaceUri = scope.resolve(element.name.prefix);
  }

  final XmlElement element;
  final Iterator<XmlElement> childElements;
  final List<String> declared;
  late final String? namespaceUri;
  final List<GpxExtensionNode> children = [];

  GpxExtensionNode build() {
    final attributes = <String, String>{
      for (final attribute in element.attributes)
        attribute.name.prefix != null && attribute.name.prefix!.isNotEmpty
                ? '${attribute.name.prefix}:${attribute.name.local}'
                : attribute.name.local:
            attribute.value,
    };
    String? textContent;
    for (final child in element.children) {
      if (child is XmlText) {
        final trimmed = child.value.trim();
        if (trimmed.isNotEmpty) {
          textContent = (textContent ?? '') + trimmed;
        }
      }
    }
    return GpxExtensionNode(
      name: element.name.local,
      namespacePrefix: element.name.prefix,
      namespaceUri: namespaceUri,
      value: textContent,
      attributes: attributes,
      children: children,
    );
  }
}
