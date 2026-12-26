// SPDX-License-Identifier: BSD-3-Clause
import 'package:xml/xml.dart';

/// The builder the GPX and TCX writers build their documents with.
///
/// `XmlBuilder` is deprecated in favour of `XmlNodeBuilder`, which the oldest
/// xml versions this package accepts do not have; this alias is the one place
/// that names it.
// ignore: deprecated_member_use
typedef DocumentBuilder = XmlBuilder;
