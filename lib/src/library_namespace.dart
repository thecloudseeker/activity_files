// SPDX-License-Identifier: BSD-3-Clause

/// Namespace of the elements this library writes into a format's extension
/// areas. An identifier, compared by string equality; its schema is at
/// [librarySchemaLocation].
const String libraryNamespace =
    'https://schemas.eikedreier.com/activity_files/v1';

/// Where the XSD for [libraryNamespace] is published. Every GPX and TCX
/// file names it in `xsi:schemaLocation`, so a validator that checks
/// foreign elements strictly, as GPX 1.0 does, can check ours.
const String librarySchemaLocation = '$libraryNamespace.xsd';

/// The `xsi:schemaLocation` pair for [libraryNamespace].
const String librarySchemaLocationPair =
    '$libraryNamespace $librarySchemaLocation';

/// The library namespace before [libraryNamespace] replaced it; still read.
const String legacyLibraryNamespace =
    'https://schemas.activityfiles.dev/extensions';

/// The element in a TCX lap's extensions that lists, space-separated, the
/// required lap elements the encoder filled with the schema's neutral value
/// because the activity had none, so the parser reads them back as absent.
const String tcxDefaultedFieldsElement = 'DefaultedFields';

/// The element in a GPX track point's extensions that holds the channel
/// values no Garmin extension defines, one [libraryChannelElement] each.
const String libraryChannelsElement = 'channels';

/// One channel value in [libraryChannelsElement], its channel id in the
/// `id` attribute.
const String libraryChannelElement = 'channel';
