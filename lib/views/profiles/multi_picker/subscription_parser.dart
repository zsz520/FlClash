import 'dart:convert';

import 'package:fl_clash/common/yaml.dart';

import 'picker_models.dart';

final _schemePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://');
final _nodeSchemePattern = RegExp(
  r'(?im)^\s*(?:ss|ssr|vmess|vless|trojan|hysteria2?|hy2|tuic|socks5?|socks|anytls)://',
);

class _HostPort {
  final String host;
  final int port;

  const _HostPort(this.host, this.port);
}

String _safeDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

String _stripBrackets(String value) {
  final text = value.trim();
  if (text.startsWith('[') && text.endsWith(']')) {
    return text.substring(1, text.length - 1);
  }
  return text;
}

int? _toPort(Object? value) {
  final port = int.tryParse('${value ?? ''}'.trim());
  if (port == null || port <= 0 || port >= 65536) {
    return null;
  }
  return port;
}

_HostPort? _splitHostPort(String value) {
  final input = value.trim();
  if (input.isEmpty) {
    return null;
  }
  if (input.startsWith('[')) {
    final end = input.indexOf(']');
    if (end < 0 || end + 1 >= input.length || input[end + 1] != ':') {
      return null;
    }
    final host = input.substring(1, end);
    final port = _toPort(input.substring(end + 2));
    return port == null ? null : _HostPort(host, port);
  }
  final colon = input.lastIndexOf(':');
  if (colon < 0) {
    return null;
  }
  final host = input.substring(0, colon);
  final port = _toPort(input.substring(colon + 1));
  return host.isEmpty || port == null ? null : _HostPort(host, port);
}

String? decodeBase64Loose(String input) {
  var value = input
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('-', '+')
      .replaceAll('_', '/');
  if (value.isEmpty || !RegExp(r'^[A-Za-z0-9+/]*={0,2}$').hasMatch(value)) {
    return null;
  }
  if (value.length % 4 == 1) {
    return null;
  }
  value = value.padRight((value.length + 3) ~/ 4 * 4, '=');
  try {
    return utf8.decode(base64.decode(value), allowMalformed: true);
  } catch (_) {
    return null;
  }
}

String? _decodeBase64Param(String? value) {
  if (value == null) {
    return null;
  }
  return decodeBase64Loose(value) ??
      decodeBase64Loose(value.replaceAll(' ', '+'));
}

Map<String, dynamic>? _asMap(Object? value) {
  if (value is! Map) {
    return null;
  }
  final result = <String, dynamic>{};
  value.forEach((key, item) {
    result[key.toString()] = _plain(item);
  });
  return result;
}

Object? _plain(Object? value) {
  if (value is Map) {
    return _asMap(value);
  }
  if (value is List) {
    return value.map(_plain).toList();
  }
  return value;
}

Object? _clean(Object? value) {
  if (value is Map) {
    final result = <String, dynamic>{};
    value.forEach((key, item) {
      if (item == null) {
        return;
      }
      final cleaned = _clean(item);
      if (cleaned != null) {
        result[key.toString()] = cleaned;
      }
    });
    return result;
  }
  if (value is List) {
    return value
        .map(_clean)
        .where((item) => item != null)
        .toList();
  }
  return value;
}

Map<String, dynamic>? _normalizeProxy(
  Map<String, dynamic> proxy,
  String fallbackName,
) {
  final port = _toPort(proxy['port']);
  final server = _stripBrackets(proxy['server']?.toString() ?? '');
  final type = proxy['type']?.toString() ?? '';
  if (port == null || server.isEmpty || type.isEmpty) {
    return null;
  }
  final result = _clean(proxy) as Map<String, dynamic>;
  final rawName = proxy['name']?.toString().trim() ?? '';
  result['name'] = rawName.isNotEmpty
      ? rawName
      : (fallbackName.isNotEmpty
            ? fallbackName
            : '${type.toUpperCase()} $server:$port');
  result['server'] = server;
  result['port'] = port;
  return result;
}

Map<String, String> _queryOf(Uri uri) {
  try {
    return uri.queryParameters;
  } catch (_) {
    return const {};
  }
}

Map<String, String> _parseQuery(String query) {
  if (query.isEmpty) {
    return const {};
  }
  try {
    return Uri.splitQueryString(query);
  } catch (_) {
    return const {};
  }
}

String _param(Map<String, String> params, String key, [String fallback = '']) {
  return params[key] ?? fallback;
}

bool _isTruthy(String value) {
  final lower = value.toLowerCase();
  return lower == '1' || lower == 'true';
}

String? _uriPort(Uri uri, {int? fallback}) {
  if (uri.hasPort) {
    final port = _toPort(uri.port);
    if (port != null) {
      return '$port';
    }
  }
  return fallback?.toString();
}

void _applyTransport(
  Map<String, dynamic> proxy, {
  String? network,
  String? path,
  String? host,
  String? serviceName,
  String? headerType,
}) {
  final transport = (network ?? 'tcp').toLowerCase();
  final transportPath = (path ?? '').trim();
  final transportHost = (host ?? '').trim();
  final service = (serviceName ?? '').trim();
  if (transport == 'ws') {
    proxy['network'] = 'ws';
    final wsOpts = <String, dynamic>{
      'path': transportPath.isEmpty ? '/' : transportPath,
    };
    if (transportHost.isNotEmpty) {
      wsOpts['headers'] = {'Host': transportHost};
    }
    proxy['ws-opts'] = wsOpts;
  } else if (transport == 'grpc') {
    proxy['network'] = 'grpc';
    proxy['grpc-opts'] = {
      'grpc-service-name': service.isNotEmpty
          ? service
          : (transportPath.isNotEmpty ? transportPath : ''),
    };
  } else if (transport == 'h2') {
    proxy['network'] = 'h2';
    proxy['h2-opts'] = {
      'path': transportPath.isEmpty ? '/' : transportPath,
      if (transportHost.isNotEmpty) 'host': [transportHost],
    };
  } else if (transport == 'http') {
    proxy['network'] = 'http';
    proxy['http-opts'] = {
      'path': [transportPath.isEmpty ? '/' : transportPath],
      if (transportHost.isNotEmpty)
        'headers': {
          'Host': [transportHost],
        },
    };
  } else if (transport == 'tcp' &&
      (headerType ?? '').toLowerCase() == 'http') {
    proxy['network'] = 'http';
    proxy['http-opts'] = {
      'path': [transportPath.isEmpty ? '/' : transportPath],
      if (transportHost.isNotEmpty)
        'headers': {
          'Host': [transportHost],
        },
    };
  } else if (transport.isNotEmpty && transport != 'tcp') {
    proxy['network'] = transport;
  }
}

Map<String, dynamic>? _parseSs(String uri, String fallbackName) {
  final raw = uri.substring(5);
  final hashIndex = raw.indexOf('#');
  final name = hashIndex >= 0
      ? _safeDecode(raw.substring(hashIndex + 1))
      : fallbackName;
  var body = hashIndex >= 0 ? raw.substring(0, hashIndex) : raw;
  var query = '';
  final queryIndex = body.indexOf('?');
  if (queryIndex >= 0) {
    query = body.substring(queryIndex + 1);
    body = body.substring(0, queryIndex);
  }

  late String method;
  late String password;
  late _HostPort hostPort;
  if (body.contains('@')) {
    final at = body.lastIndexOf('@');
    final userInfo = body.substring(0, at);
    var hostPart = body.substring(at + 1);
    if (hostPart.endsWith('/')) {
      hostPart = hostPart.substring(0, hostPart.length - 1);
    }
    final parsedHost = _splitHostPort(hostPart);
    if (parsedHost == null) {
      return null;
    }
    hostPort = parsedHost;
    final decodedUserInfo = decodeBase64Loose(userInfo);
    final credentials =
        decodedUserInfo != null && decodedUserInfo.contains(':')
        ? decodedUserInfo
        : _safeDecode(userInfo);
    final colon = credentials.indexOf(':');
    if (colon < 0) {
      return null;
    }
    method = credentials.substring(0, colon);
    password = credentials.substring(colon + 1);
  } else {
    final decoded = decodeBase64Loose(body);
    if (decoded == null) {
      return null;
    }
    final at = decoded.lastIndexOf('@');
    if (at < 0) {
      return null;
    }
    final credentials = decoded.substring(0, at);
    final parsedHost = _splitHostPort(decoded.substring(at + 1));
    if (parsedHost == null) {
      return null;
    }
    hostPort = parsedHost;
    final colon = credentials.indexOf(':');
    if (colon < 0) {
      return null;
    }
    method = credentials.substring(0, colon);
    password = credentials.substring(colon + 1);
  }

  final proxy = <String, dynamic>{
    'name': name,
    'type': 'ss',
    'server': hostPort.host,
    'port': hostPort.port,
    'cipher': method,
    'password': password,
    'udp': true,
  };

  if (query.isNotEmpty) {
    final params = _parseQuery(query);
    final plugin = _param(params, 'plugin');
    if (plugin.isNotEmpty) {
      final parts = plugin.split(';');
      final pluginName = parts.first;
      final options = <String, Object?>{};
      for (final part in parts.skip(1)) {
        final equals = part.indexOf('=');
        if (equals >= 0) {
          options[part.substring(0, equals)] = part.substring(equals + 1);
        } else {
          options[part] = true;
        }
      }
      if (pluginName == 'obfs-local' || pluginName == 'simple-obfs') {
        proxy['plugin'] = 'obfs';
        proxy['plugin-opts'] = {
          'mode': options['obfs'] ?? 'http',
          'host': options['obfs-host'] ?? '',
        };
      } else if (pluginName == 'v2ray-plugin') {
        final tlsValue = options['tls'];
        proxy['plugin'] = 'v2ray-plugin';
        proxy['plugin-opts'] = {
          'mode': options['mode'] ?? 'websocket',
          'tls': tlsValue == true || tlsValue == 'true',
          'host': options['host'] ?? '',
          'path': options['path'] ?? '/',
        };
      } else {
        proxy['plugin'] = pluginName;
        proxy['plugin-opts'] = options;
      }
    }
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseSsr(String uri, String fallbackName) {
  final payload = uri.substring(6).split('#').first;
  final decoded = decodeBase64Loose(payload);
  if (decoded == null) {
    return null;
  }
  final separator = decoded.indexOf('/?');
  final main = separator >= 0 ? decoded.substring(0, separator) : decoded;
  final query = separator >= 0 ? decoded.substring(separator + 2) : '';
  final match = RegExp(
    r'^(.+):(\d+):([^:]+):([^:]+):([^:]+):([^:]+)$',
  ).firstMatch(main);
  if (match == null) {
    return null;
  }
  final params = _parseQuery(query);
  final name =
      _decodeBase64Param(params['remarks']) ??
      (fallbackName.isEmpty ? 'SSR' : fallbackName);
  final proxy = <String, dynamic>{
    'name': name,
    'type': 'ssr',
    'server': match.group(1),
    'port': _toPort(match.group(2)),
    'cipher': match.group(4),
    'password': _decodeBase64Param(match.group(6)) ?? '',
    'protocol': match.group(3),
    'obfs': match.group(5),
    'udp': true,
  };
  final protocolParam = _decodeBase64Param(params['protoparam']);
  final obfsParam = _decodeBase64Param(params['obfsparam']);
  if (protocolParam != null && protocolParam.isNotEmpty) {
    proxy['protocol-param'] = protocolParam;
  }
  if (obfsParam != null && obfsParam.isNotEmpty) {
    proxy['obfs-param'] = obfsParam;
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseVmess(String uri, String fallbackName) {
  final decoded = decodeBase64Loose(uri.substring(8));
  if (decoded == null) {
    return null;
  }
  Object? data;
  try {
    data = jsonDecode(decoded);
  } catch (_) {
    return null;
  }
  final map = _asMap(data);
  if (map == null) {
    return null;
  }
  final server = (map['add']?.toString() ?? '').trim();
  final port = _toPort(map['port']);
  if (server.isEmpty || port == null || map['id'] == null) {
    return null;
  }
  final tlsValue = map['tls'];
  final tls =
      tlsValue == true ||
      <String>{'tls', 'true', '1'}.contains(
        (tlsValue?.toString() ?? '').toLowerCase(),
      );
  final sni = (map['sni']?.toString() ?? '').trim();
  final host = (map['host']?.toString() ?? '').trim();
  final proxy = <String, dynamic>{
    'name': (map['ps']?.toString() ?? '').isNotEmpty
        ? map['ps'].toString()
        : fallbackName,
    'type': 'vmess',
    'server': server,
    'port': port,
    'uuid': map['id'].toString(),
    'alterId': int.tryParse('${map['aid'] ?? 0}') ?? 0,
    'cipher':
        map['scy']?.toString() ?? map['security']?.toString() ?? 'auto',
    'udp': true,
  };
  if (tls) {
    proxy['tls'] = true;
    if (sni.isNotEmpty || host.isNotEmpty) {
      proxy['servername'] = sni.isNotEmpty ? sni : host;
    }
  }
  final alpn = map['alpn']?.toString() ?? '';
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  if (map['fp'] != null && map['fp'].toString().isNotEmpty) {
    proxy['client-fingerprint'] = map['fp'].toString();
  }
  _applyTransport(
    proxy,
    network: map['net']?.toString() ?? 'tcp',
    path: map['path']?.toString() ?? '',
    host: host,
    headerType: map['type']?.toString() ?? '',
  );
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseVless(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed));
  final uuid = _safeDecode(parsed.userInfo);
  if (server.isEmpty || port == null || uuid.isEmpty) {
    return null;
  }
  final params = _queryOf(parsed);
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'vless',
    'server': server,
    'port': port,
    'uuid': uuid,
    'udp': true,
  };
  final flow = _param(params, 'flow');
  if (flow.isNotEmpty) {
    proxy['flow'] = flow;
  }
  final security = _param(params, 'security').toLowerCase();
  final tlsEnabled =
      security == 'tls' ||
      security == 'reality' ||
      _param(params, 'tls') == 'tls';
  if (tlsEnabled) {
    proxy['tls'] = true;
    final servername =
        _param(params, 'sni').isNotEmpty
        ? _param(params, 'sni')
        : (_param(params, 'serverName').isNotEmpty
              ? _param(params, 'serverName')
              : (_param(params, 'peer').isNotEmpty
                    ? _param(params, 'peer')
                    : server));
    proxy['servername'] = servername;
    final insecure =
        _param(params, 'allowInsecure').isNotEmpty
        ? _param(params, 'allowInsecure')
        : _param(params, 'insecure');
    if (_isTruthy(insecure)) {
      proxy['skip-cert-verify'] = true;
    }
    final fingerprint = _param(params, 'fp');
    if (fingerprint.isNotEmpty) {
      proxy['client-fingerprint'] = fingerprint;
    }
    final alpn = _param(params, 'alpn');
    if (alpn.isNotEmpty) {
      proxy['alpn'] = alpn
          .split(',')
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
  }
  if (security == 'reality') {
    final publicKey = _param(params, 'pbk');
    if (publicKey.isNotEmpty) {
      proxy['reality-opts'] = {
        'public-key': publicKey,
        if (params.containsKey('sid')) 'short-id': params['sid'],
      };
    }
    if (!proxy.containsKey('client-fingerprint')) {
      proxy['client-fingerprint'] = 'chrome';
    }
  }
  _applyTransport(
    proxy,
    network:
        _param(params, 'type').isNotEmpty
        ? _param(params, 'type')
        : (_param(params, 'network').isNotEmpty
              ? _param(params, 'network')
              : 'tcp'),
    path: _param(params, 'path'),
    host: _param(params, 'host'),
    serviceName: _param(params, 'serviceName'),
    headerType: _param(params, 'headerType'),
  );
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseTrojan(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed));
  final password = _safeDecode(parsed.userInfo);
  if (server.isEmpty || port == null || password.isEmpty) {
    return null;
  }
  final params = _queryOf(parsed);
  final insecure =
      _param(params, 'allowInsecure').isNotEmpty
      ? _param(params, 'allowInsecure')
      : _param(params, 'insecure');
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'trojan',
    'server': server,
    'port': port,
    'password': password,
    'sni':
        _param(params, 'sni').isNotEmpty
        ? _param(params, 'sni')
        : (_param(params, 'peer').isNotEmpty
              ? _param(params, 'peer')
              : (_param(params, 'host').isNotEmpty
                    ? _param(params, 'host')
                    : server)),
    'udp': true,
  };
  if (_isTruthy(insecure)) {
    proxy['skip-cert-verify'] = true;
  }
  final alpn = _param(params, 'alpn');
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  _applyTransport(
    proxy,
    network: _param(params, 'type').isNotEmpty ? _param(params, 'type') : 'tcp',
    path: _param(params, 'path'),
    host: _param(params, 'host'),
    serviceName: _param(params, 'serviceName'),
  );
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseHysteria2(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed, fallback: 443));
  if (server.isEmpty || port == null) {
    return null;
  }
  final params = _queryOf(parsed);
  var password = _param(params, 'auth');
  if (password.isEmpty) {
    password = _safeDecode(parsed.userInfo);
  }
  if (password.isEmpty) {
    return null;
  }
  final insecure =
      _param(params, 'insecure').isNotEmpty
      ? _param(params, 'insecure')
      : _param(params, 'allowInsecure');
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'hysteria2',
    'server': server,
    'port': port,
    'password': password,
    'sni':
        _param(params, 'sni').isNotEmpty
        ? _param(params, 'sni')
        : (_param(params, 'peer').isNotEmpty
              ? _param(params, 'peer')
              : server),
    'udp': true,
  };
  if (_isTruthy(insecure)) {
    proxy['skip-cert-verify'] = true;
  }
  final alpn = _param(params, 'alpn');
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final obfs = _param(params, 'obfs');
  if (obfs.isNotEmpty) {
    proxy['obfs'] = obfs;
    final obfsPassword = _param(params, 'obfs-password').isNotEmpty
        ? _param(params, 'obfs-password')
        : _param(params, 'obfs_password');
    if (obfsPassword.isNotEmpty) {
      proxy['obfs-password'] = obfsPassword;
    }
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseHysteria(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed));
  if (server.isEmpty || port == null) {
    return null;
  }
  final params = _queryOf(parsed);
  final insecure =
      _param(params, 'insecure').isNotEmpty
      ? _param(params, 'insecure')
      : _param(params, 'allowInsecure');
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'hysteria',
    'server': server,
    'port': port,
    'auth-str': _param(params, 'auth').isNotEmpty
        ? _param(params, 'auth')
        : _safeDecode(parsed.userInfo),
    'up':
        _param(params, 'upmbps').isNotEmpty
        ? _param(params, 'upmbps')
        : (_param(params, 'up').isNotEmpty ? _param(params, 'up') : '10'),
    'down':
        _param(params, 'downmbps').isNotEmpty
        ? _param(params, 'downmbps')
        : (_param(params, 'down').isNotEmpty ? _param(params, 'down') : '50'),
    'protocol': _param(params, 'protocol').isNotEmpty
        ? _param(params, 'protocol')
        : 'udp',
    'sni':
        _param(params, 'peer').isNotEmpty
        ? _param(params, 'peer')
        : (_param(params, 'sni').isNotEmpty
              ? _param(params, 'sni')
              : server),
  };
  if (_isTruthy(insecure)) {
    proxy['skip-cert-verify'] = true;
  }
  final alpn = _param(params, 'alpn');
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseTuic(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed));
  final userInfo = _safeDecode(parsed.userInfo);
  final separator = userInfo.indexOf(':');
  if (server.isEmpty || port == null || separator < 0) {
    return null;
  }
  final uuid = userInfo.substring(0, separator);
  final password = userInfo.substring(separator + 1);
  if (uuid.isEmpty || password.isEmpty) {
    return null;
  }
  final params = _queryOf(parsed);
  final insecure =
      _param(params, 'allow_insecure').isNotEmpty
      ? _param(params, 'allow_insecure')
      : _param(params, 'insecure');
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'tuic',
    'server': server,
    'port': port,
    'uuid': uuid,
    'password': password,
    'sni':
        _param(params, 'sni').isNotEmpty ? _param(params, 'sni') : server,
    'congestion-controller':
        _param(params, 'congestion_control').isNotEmpty
        ? _param(params, 'congestion_control')
        : (_param(params, 'congestion-controller').isNotEmpty
              ? _param(params, 'congestion-controller')
              : 'bbr'),
    'udp-relay-mode':
        _param(params, 'udp_relay_mode').isNotEmpty
        ? _param(params, 'udp_relay_mode')
        : (_param(params, 'udp-relay-mode').isNotEmpty
              ? _param(params, 'udp-relay-mode')
              : 'native'),
    'udp': true,
  };
  final alpn = _param(params, 'alpn');
  proxy['alpn'] = alpn.isNotEmpty
      ? alpn
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList()
      : ['h3'];
  if (_isTruthy(insecure)) {
    proxy['skip-cert-verify'] = true;
  }
  if (_param(params, 'disable_sni') == '1') {
    proxy['disable-sni'] = true;
  }
  if (_param(params, 'reduce_rtt') == '1') {
    proxy['reduce-rtt'] = true;
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseSocks(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed));
  if (server.isEmpty || port == null) {
    return null;
  }
  var username = _safeDecode(parsed.userInfo);
  var password = '';
  final separator = username.indexOf(':');
  if (separator >= 0) {
    password = username.substring(separator + 1);
    username = username.substring(0, separator);
  } else if (parsed.scheme == 'socks' && username.isNotEmpty) {
    final decoded = decodeBase64Loose(username);
    if (decoded != null && decoded.contains(':')) {
      final decodedSeparator = decoded.indexOf(':');
      username = decoded.substring(0, decodedSeparator);
      password = decoded.substring(decodedSeparator + 1);
    }
  }
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'socks5',
    'server': server,
    'port': port,
    'udp': true,
    if (username.isNotEmpty) 'username': username,
    if (password.isNotEmpty) 'password': password,
  };
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? _parseAnyTls(String uri, String fallbackName) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null) {
    return null;
  }
  final server = _stripBrackets(parsed.host);
  final port = _toPort(_uriPort(parsed, fallback: 443));
  final password = _safeDecode(parsed.userInfo);
  if (server.isEmpty || port == null || password.isEmpty) {
    return null;
  }
  final params = _queryOf(parsed);
  final insecure =
      _param(params, 'insecure').isNotEmpty
      ? _param(params, 'insecure')
      : _param(params, 'allowInsecure');
  final proxy = <String, dynamic>{
    'name': _safeDecode(parsed.fragment).isNotEmpty
        ? _safeDecode(parsed.fragment)
        : fallbackName,
    'type': 'anytls',
    'server': server,
    'port': port,
    'password': password,
    'sni':
        _param(params, 'sni').isNotEmpty ? _param(params, 'sni') : server,
    'udp': true,
  };
  if (_isTruthy(insecure)) {
    proxy['skip-cert-verify'] = true;
  }
  final fingerprint = _param(params, 'fp');
  if (fingerprint.isNotEmpty) {
    proxy['client-fingerprint'] = fingerprint;
  }
  final alpn = _param(params, 'alpn');
  if (alpn.isNotEmpty) {
    proxy['alpn'] = alpn
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return _normalizeProxy(proxy, fallbackName);
}

Map<String, dynamic>? parseUriLine(String line, String fallbackName) {
  final trimmed = line.trim();
  if (!_schemePattern.hasMatch(trimmed)) {
    return null;
  }
  final scheme = trimmed.substring(0, trimmed.indexOf(':')).toLowerCase();
  switch (scheme) {
    case 'ss':
      return _parseSs(trimmed, fallbackName);
    case 'ssr':
      return _parseSsr(trimmed, fallbackName);
    case 'vmess':
      return _parseVmess(trimmed, fallbackName);
    case 'vless':
      return _parseVless(trimmed, fallbackName);
    case 'trojan':
      return _parseTrojan(trimmed, fallbackName);
    case 'hysteria2':
    case 'hy2':
      return _parseHysteria2(trimmed, fallbackName);
    case 'hysteria':
      return _parseHysteria(trimmed, fallbackName);
    case 'tuic':
      return _parseTuic(trimmed, fallbackName);
    case 'socks':
    case 'socks5':
      return _parseSocks(trimmed, fallbackName);
    case 'anytls':
      return _parseAnyTls(trimmed, fallbackName);
    default:
      return null;
  }
}

ParsedSubscription? _tryParseClash(String text) {
  Object? data;
  try {
    data = _plain(loadPlainYaml(text));
  } catch (_) {
    return null;
  }
  List<dynamic>? raw;
  if (data is List) {
    raw = data;
  } else if (data is Map) {
    final proxies = data['proxies'] ?? data['Proxy'];
    if (proxies is List) {
      raw = proxies;
    }
  }
  if (raw == null) {
    return null;
  }
  final nodes = <Map<String, dynamic>>[];
  for (final item in raw) {
    final map = _asMap(item);
    if (map == null) {
      continue;
    }
    final normalized = _normalizeProxy(map, '节点${nodes.length + 1}');
    if (normalized != null) {
      nodes.add(normalized);
    }
  }
  if (nodes.isEmpty) {
    return null;
  }
  return ParsedSubscription(
    format: 'clash',
    nodes: nodes,
    warnings: const [],
    config: data is Map<String, dynamic> ? data : null,
  );
}

ParsedSubscription parseSubscriptionContent(
  String content, {
  String fallbackName = 'node',
}) {
  final text = content.replaceFirst(RegExp(r'^\uFEFF'), '').trim();
  if (text.isEmpty) {
    return const ParsedSubscription(
      format: 'empty',
      nodes: [],
      warnings: ['内容为空'],
    );
  }

  final clash = _tryParseClash(text);
  if (clash != null) {
    return clash;
  }

  var sourceText = text;
  var format = 'uri-list';
  if (!_nodeSchemePattern.hasMatch(text)) {
    final decoded = decodeBase64Loose(text);
    if (decoded == null) {
      return const ParsedSubscription(
        format: 'unknown',
        nodes: [],
        warnings: ['无法识别订阅格式'],
      );
    }
    final decodedClash = _tryParseClash(decoded);
    if (decodedClash != null) {
      return ParsedSubscription(
        format: 'base64',
        nodes: decodedClash.nodes,
        warnings: decodedClash.warnings,
        config: decodedClash.config,
      );
    }
    if (!_nodeSchemePattern.hasMatch(decoded)) {
      return const ParsedSubscription(
        format: 'unknown',
        nodes: [],
        warnings: ['无法识别订阅格式'],
      );
    }
    sourceText = decoded;
    format = 'base64';
  }

  final nodes = <Map<String, dynamic>>[];
  var unknownCount = 0;
  final lines = sourceText.split(RegExp(r'\r?\n'));
  for (var index = 0; index < lines.length; index += 1) {
    final line = lines[index].trim();
    if (line.isEmpty || !_schemePattern.hasMatch(line)) {
      continue;
    }
    Map<String, dynamic>? proxy;
    try {
      proxy = parseUriLine(line, '$fallbackName-${index + 1}');
    } catch (_) {
      proxy = null;
    }
    if (proxy != null) {
      nodes.add(proxy);
    } else {
      unknownCount += 1;
    }
  }
  final warnings = <String>[];
  if (unknownCount > 0) {
    warnings.add('有 $unknownCount 行节点格式未识别');
  }
  if (nodes.isEmpty) {
    warnings.add('未解析到可用节点');
  }
  return ParsedSubscription(format: format, nodes: nodes, warnings: warnings);
}
