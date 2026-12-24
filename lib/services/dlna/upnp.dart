import 'package:mornye/services/dlna/catalog.dart';
import 'package:xml/xml.dart';

const mediaServerType = 'urn:schemas-upnp-org:device:MediaServer:1';
const contentDirectory = 'urn:schemas-upnp-org:service:ContentDirectory:1';
const connectionManager = 'urn:schemas-upnp-org:service:ConnectionManager:1';
const _envelope = 'http://schemas.xmlsoap.org/soap/envelope/';
const _services = {
  'content': contentDirectory,
  'connection': connectionManager,
};

String deviceDescription(String uuid, String base) {
  final services = StringBuffer();
  for (final entry in _services.entries) {
    final name = entry.value.split(':')[3];
    services.write(
      '<service><serviceType>${entry.value}</serviceType>'
      '<serviceId>urn:upnp-org:serviceId:$name</serviceId>'
      '<SCPDURL>$base/${entry.key}.xml</SCPDURL>'
      '<controlURL>$base/${entry.key}</controlURL>'
      '<eventSubURL>$base/${entry.key}/events</eventSubURL></service>',
    );
  }
  return '<?xml version="1.0" encoding="utf-8"?>'
      '<root xmlns="urn:schemas-upnp-org:device-1-0">'
      '<specVersion><major>1</major><minor>0</minor></specVersion>'
      '<device><deviceType>$mediaServerType</deviceType>'
      '<friendlyName>Mornye</friendlyName><manufacturer>Mornye</manufacturer>'
      '<modelName>Mornye Music Server</modelName><UDN>$uuid</UDN>'
      '<serviceList>$services</serviceList></device></root>';
}

// Keep the advertised arguments and the accepted actions together.
const _actions = {
  'content': {
    'Browse': (
      'ObjectID BrowseFlag Filter StartingIndex RequestedCount SortCriteria',
      'Result NumberReturned TotalMatches UpdateID',
    ),
    'GetSearchCapabilities': ('', 'SearchCaps'),
    'GetSortCapabilities': ('', 'SortCaps'),
    'GetSystemUpdateID': ('', 'Id'),
  },
  'connection': {
    'GetProtocolInfo': ('', 'Source Sink'),
    'GetCurrentConnectionIDs': ('', 'ConnectionIDs'),
    'GetCurrentConnectionInfo': (
      'ConnectionID',
      'RcsID AVTransportID ProtocolInfo PeerConnectionManager PeerConnectionID Direction Status',
    ),
  },
};

String? serviceDescription(String name) {
  final actions = _actions[name];
  if (actions == null) return null;
  final xml = StringBuffer(
    '<?xml version="1.0"?>'
    '<scpd xmlns="urn:schemas-upnp-org:service-1-0">'
    '<specVersion><major>1</major><minor>0</minor></specVersion><actionList>',
  );
  final variables = <String>{};
  for (final action in actions.entries) {
    xml.write('<action><name>${action.key}</name><argumentList>');
    final (inputs, outputs) = action.value;
    for (final (dir, args) in [('in', inputs), ('out', outputs)]) {
      if (args.isEmpty) continue;
      for (final arg in args.split(' ')) {
        variables.add(arg);
        xml.write(
          '<argument><name>$arg</name><direction>$dir</direction>'
          '<relatedStateVariable>A_ARG_TYPE_$arg</relatedStateVariable></argument>',
        );
      }
    }
    xml.write('</argumentList></action>');
  }
  xml.write('</actionList><serviceStateTable>');
  for (final arg in variables) {
    final type = switch (arg) {
      'StartingIndex' ||
      'RequestedCount' ||
      'NumberReturned' ||
      'TotalMatches' ||
      'Id' ||
      'UpdateID' => 'ui4',
      'ConnectionID' ||
      'RcsID' ||
      'AVTransportID' ||
      'PeerConnectionID' => 'i4',
      _ => 'string',
    };
    xml.write(
      '<stateVariable sendEvents="no"><name>A_ARG_TYPE_$arg</name><dataType>$type</dataType>',
    );
    if (arg == 'BrowseFlag') {
      xml.write(
        '<allowedValueList><allowedValue>BrowseMetadata</allowedValue>'
        '<allowedValue>BrowseDirectChildren</allowedValue></allowedValueList>',
      );
    }
    xml.write('</stateVariable>');
  }
  xml.write('</serviceStateTable></scpd>');
  return xml.toString();
}

typedef SoapReply = ({int status, String xml});

String _soap(String body) =>
    '<?xml version="1.0" encoding="utf-8"?>'
    '<s:Envelope xmlns:s="$_envelope" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
    '<s:Body>$body</s:Body></s:Envelope>';

SoapReply _fault(int code, String message) => (
  status: 500,
  xml: _soap(
    '<s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>'
    '<detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0">'
    '<errorCode>$code</errorCode><errorDescription>$message</errorDescription>'
    '</UPnPError></detail></s:Fault>',
  ),
);

SoapReply soapReply(
  String service,
  String request,
  String base,
  DlnaCatalog catalog,
  int revision,
) {
  if (request.contains('<!')) return _fault(402, 'Invalid Args');
  final XmlElement? call;
  try {
    final root = XmlDocument.parse(request).rootElement;
    call = root.childElements
        .where((e) => e.name.local == 'Body')
        .firstOrNull
        ?.childElements
        .single;
  } on Object {
    return _fault(402, 'Invalid Args');
  }
  final action = call?.name.local;
  final type = _services[service];
  if (call == null ||
      type == null ||
      _actions[service]?[action] == null ||
      call.name.namespaceUri != type) {
    return _fault(401, 'Invalid Action');
  }
  final args = {
    for (final field in call.childElements)
      field.name.local: field.innerText.trim(),
  };
  final String output;
  switch (action) {
    case 'Browse':
      final flag = args['BrowseFlag'];
      final start = int.tryParse(args['StartingIndex'] ?? '0');
      final count = int.tryParse(args['RequestedCount'] ?? '0');
      if (flag != 'BrowseMetadata' && flag != 'BrowseDirectChildren' ||
          start == null ||
          count == null ||
          start < 0 ||
          count < 0) {
        return _fault(402, 'Invalid Args');
      }
      final page = catalog.browse(
        args['ObjectID'] ?? '',
        base,
        metadata: flag == 'BrowseMetadata',
        start: start,
        count: count,
      );
      if (page == null) return _fault(701, 'No Such Object');
      output =
          '<Result>${xmlText(page.didl)}</Result><NumberReturned>${page.returned}</NumberReturned>'
          '<TotalMatches>${page.total}</TotalMatches><UpdateID>$revision</UpdateID>';
    case 'GetSystemUpdateID':
      output = '<Id>$revision</Id>';
    case 'GetSortCapabilities':
      output = '<SortCaps></SortCaps>';
    case 'GetSearchCapabilities':
      output = '<SearchCaps></SearchCaps>';
    case 'GetProtocolInfo':
      final protocols = dlnaFormats.values.toSet().map(
        (mime) => 'http-get:*:$mime:*',
      );
      output = '<Source>${protocols.join(',')}</Source><Sink></Sink>';
    case 'GetCurrentConnectionIDs':
      output = '<ConnectionIDs>0</ConnectionIDs>';
    case 'GetCurrentConnectionInfo':
      if (args['ConnectionID'] != '0') {
        return _fault(706, 'Invalid Connection Reference');
      }
      output =
          '<RcsID>-1</RcsID><AVTransportID>-1</AVTransportID><ProtocolInfo></ProtocolInfo>'
          '<PeerConnectionManager></PeerConnectionManager><PeerConnectionID>-1</PeerConnectionID>'
          '<Direction>Output</Direction><Status>OK</Status>';
    default:
      return _fault(401, 'Invalid Action');
  }
  return (
    status: 200,
    xml: _soap(
      '<u:${action}Response xmlns:u="$type">$output</u:${action}Response>',
    ),
  );
}
