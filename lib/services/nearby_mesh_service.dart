import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:ather_messenger/services/crypto_service.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/services/geo_limit.dart';
import 'package:ather_messenger/services/location_service.dart';
import 'package:ather_messenger/services/network_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NearbyMeshService {
  static final NearbyMeshService _instance = NearbyMeshService._internal();
  factory NearbyMeshService() => _instance;
  NearbyMeshService._internal();

  final Strategy strategy = Strategy.P2P_CLUSTER;

  /// Одинаковый на обоих устройствах: иначе Android Nearby Connections
  /// не покажет endpoint при discovery.
  static const String serviceId = 'com.ather.messenger';

  final CryptoService _cryptoService = CryptoService();
  final DBService _dbService = DBService();

  final Map<String, String> discoveredEndpoints = {};
  final Map<String, String> connectedEndpoints = {};
  final Map<String, String> peerUserIds = {};
  final Map<String, String> peerNames = {};

  /// Последняя оценка дальности по каждому пиру (GPS или RSSI).
  final Map<String, PeerDistance> peerDistance = {};

  /// Автозапуск (из P2pController): не перезапускаем вручную открытый радар.
  bool _autoStarted = false;
  bool get isAutoStarted => _autoStarted;

  Function(String endpointId, String name)? onDeviceFound;
  Function(String endpointId)? onDeviceLost;
  Function(String endpointId, String name)? onConnected;
  Function(String endpointId)? onDisconnected;
  Function(String endpointId, String userId)? onPeerIdentified;
  Function(String senderName, String message)? onMessageReceived;

  bool _isAdvertising = false;
  bool _isDiscovering = false;

  bool get isAdvertising => _isAdvertising;
  bool get isDiscovering => _isDiscovering;

  Future<bool> startAdvertising(String userName) async {
    try {
      debugPrint('SYS// RADAR: advertise START user=$userName '
          'serviceId=$serviceId strategy=${strategy.name}');
      bool a = await Nearby().startAdvertising(
        userName,
        strategy,
        serviceId: serviceId,
        onConnectionInitiated: _onConnectionInitiated,
        onConnectionResult: (id, status) {
          debugPrint('SYS// RADAR: advertise connection $id -> $status');
          if (status == Status.CONNECTED) {
            final name = discoveredEndpoints[id] ?? 'Peer';
            connectedEndpoints[id] = name;
            onConnected?.call(id, name);
            _sendHello(id);
          }
        },
        onDisconnected: (id) {
          debugPrint('SYS// RADAR: advertise disconnected $id');
          connectedEndpoints.remove(id);
          onDisconnected?.call(id);
        },
      );
      _isAdvertising = a;
      debugPrint('SYS// RADAR: advertise RESULT=$a');
      return a;
    } catch (e) {
      debugPrint('SYS// RADAR: advertise ERROR: $e');
      return false;
    }
  }

  Future<bool> startDiscovery(String userName) async {
    try {
      debugPrint('SYS// RADAR: discover START user=$userName '
          'serviceId=$serviceId strategy=${strategy.name}');
      bool d = await Nearby().startDiscovery(
        userName,
        strategy,
        serviceId: serviceId,
        onEndpointFound: (id, name, serviceId) {
          debugPrint(
              'SYS// RADAR: endpoint FOUND id=$id name=$name service=$serviceId');
          discoveredEndpoints[id] = name;
          onDeviceFound?.call(id, name);
        },
        onEndpointLost: (id) {
          debugPrint('SYS// RADAR: endpoint LOST id=$id');
          if (id != null) {
            discoveredEndpoints.remove(id);
            onDeviceLost?.call(id);
          }
        },
      );
      _isDiscovering = d;
      debugPrint('SYS// RADAR: discover RESULT=$d');
      return d;
    } catch (e) {
      debugPrint('SYS// RADAR: discover ERROR: $e');
      return false;
    }
  }

  Future<void> connectToDevice(String userName, String endpointId) async {
    try {
      debugPrint('SYS// RADAR: connect REQUEST endpoint=$endpointId');
      await Nearby().requestConnection(
        userName,
        endpointId,
        onConnectionInitiated: _onConnectionInitiated,
        onConnectionResult: (id, status) {
          debugPrint('SYS// RADAR: connect $id -> $status');
          if (status == Status.CONNECTED) {
            final name = discoveredEndpoints[id] ?? 'Peer';
            connectedEndpoints[id] = name;
            onConnected?.call(id, name);
            _sendHello(id);
          }
        },
        onDisconnected: (id) {
          debugPrint('SYS// RADAR: peer disconnected $id');
          connectedEndpoints.remove(id);
          onDisconnected?.call(id);
        },
      );
    } catch (e) {
      debugPrint('SYS// RADAR: connect ERROR: $e');
    }
  }

  void _onConnectionInitiated(String id, ConnectionInfo info) {
    debugPrint(
        'SYS// RADAR: connection INITIATED id=$id name=${info.endpointName}');
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: (endId, payload) {
        if (payload.type == PayloadType.BYTES && payload.bytes != null) {
          _handleIncomingBytes(endId, payload.bytes!);
        }
      },
    );
    // Обмениваемся user_id, чтобы chat_id совпадал на обоих устройствах.
    _sendHello(id);
  }

  // ✅ Одинаковый chat_id для обоих устройств: сортируем пару user_id.
  String _getOfflineChatId(String a, String b) {
    final list = [a, b]..sort();
    return 'offline_${list[0]}_${list[1]}';
  }

  String chatIdForPeer(String endpointId) {
    final myId = Supabase.instance.client.auth.currentUser?.id ?? 'me';
    final peerId = peerUserIds[endpointId] ?? endpointId;
    return _getOfflineChatId(myId, peerId);
  }

  String _myName() {
    final user = Supabase.instance.client.auth.currentUser;
    return user?.userMetadata?['username']?.toString() ??
        user?.email?.split('@').first ??
        'Ather';
  }

  Future<void> requestPeerInfo(String endpointId) => _sendHello(endpointId);

  Future<void> _sendHello(String endpointId) async {
    try {
      final myId = Supabase.instance.client.auth.currentUser?.id ?? 'me';
      final position = await LocationService.instance.currentPosition();
      final payload = jsonEncode({
        'type': 'hello',
        'user_id': myId,
        'name': _myName(),
        'rssi': null, // платформа не отдаёт; оставлено для будущих версий
        if (position != null) 'geo': position.toJson(),
      });
      await Nearby().sendBytesPayload(
        endpointId,
        Uint8List.fromList(utf8.encode(payload)),
      );
    } catch (e) {
      debugPrint('SYS// RADAR: hello failed: $e');
    }
  }

  String _newMessageId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(99999)}';

  Future<void> _handleIncomingBytes(String endpointId, Uint8List bytes) async {
    try {
      final rawStr = utf8.decode(bytes);
      final data = jsonDecode(rawStr);
      if (data is! Map<String, dynamic>) return;

      // Рукопожатие: запоминаем user_id собеседника.
      if (data['type'] == 'hello') {
        final peerId = (data['user_id'] ?? '').toString();
        if (peerId.isNotEmpty) {
          peerUserIds[endpointId] = peerId;
          peerNames[endpointId] = (data['name'] ?? 'Peer').toString();

          // 500-метровый лимит: GPS из handshake, иначе RSSI, иначе unknown.
          final geo = GeoPoint.fromJson(data['geo']);
          final rssi = data['rssi'] is num
              ? (data['rssi'] as num).toInt()
              : null;
          final distance = await GeoLimit.evaluate(
            peerLat: geo?.latitude,
            peerLon: geo?.longitude,
            rssi: rssi,
          );
          peerDistance[endpointId] = distance;
          debugPrint(
            'SYS// GEO: $peerId ${distance.label} '
            '(${distance.confidence.name})',
          );

          onPeerIdentified?.call(endpointId, peerId);
        }
        return;
      }

      final senderName =
          (data['sender_name'] ?? peerNames[endpointId] ?? connectedEndpoints[endpointId] ?? 'Офлайн-собеседник')
              .toString();
      final encryptedContent = (data['content'] ?? '').toString();
      final senderId = (data['sender_id'] ?? endpointId).toString();
      if (encryptedContent.isEmpty) return;

      final myId = Supabase.instance.client.auth.currentUser?.id ?? 'me';
      final chatId = _getOfflineChatId(myId, senderId);

      final chatKey = _cryptoService.hashSHA256('offline_$chatId');
      final decrypted = _cryptoService.decryptText(encryptedContent, chatKey);

      await _dbService.saveMessagesBatch([
        {
          'id': _newMessageId(),
          'chat_id': chatId,
          'sender_id': senderId,
          'content': encryptedContent,
          'decrypted_content': decrypted,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'isPending': false,
        }
      ]);

      // Мгновенно сообщаем UI (без ожидания перезагрузки).
      onMessageReceived?.call(senderName, decrypted);
    } catch (e) {
      debugPrint('SYS//: Incoming payload parse error: $e');
    }
  }

  Future<void> sendMessage(String endpointId, String text) async {
    final cleanText = text.trim();
    if (cleanText.isEmpty) return;

    try {
      // Если ещё не обменялись user_id — просим hello и ждём мгновение,
      // иначе отправитель и получатель сохранят сообщение в разные chat_id.
      if (!peerUserIds.containsKey(endpointId)) {
        await _sendHello(endpointId);
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }

      final myId = Supabase.instance.client.auth.currentUser?.id ?? 'me';
      final peerId = peerUserIds[endpointId] ?? endpointId;
      final chatId = _getOfflineChatId(myId, peerId);

      final chatKey = _cryptoService.hashSHA256('offline_$chatId');
      final encrypted = _cryptoService.encryptText(cleanText, chatKey);

      final payloadMap = {
        'content': encrypted,
        'sender_id': myId,
        'sender_name': _myName(),
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };

      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payloadMap)));
      await Nearby().sendBytesPayload(endpointId, bytes);

      await _dbService.saveMessagesBatch([
        {
          'id': _newMessageId(),
          'chat_id': chatId,
          'sender_id': 'me',
          'content': encrypted,
          'decrypted_content': cleanText,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'isPending': false,
          // SYS//: доставлено напрямую — очередь не должна дублировать в облако.
          'sentViaP2p': true,
        }
      ]);
    } catch (e) {
      debugPrint('SYS//: Send payload error: $e');
    }
  }

  /// Автозапуск из P2pController при пропаже интернета.
  ///
  /// Не трогает радар, если пользователь уже открыл его вручную.
  Future<bool> startDiscoveryAuto(String userName) async {
    if (_isDiscovering) return true;
    if (NetworkService.instance.isVpnOn) {
      debugPrint('SYS// P2P: VPN включён — Bluetooth/Wi-Fi Direct может не работать');
    }
    final ok = await startDiscovery(userName);
    if (ok) _autoStarted = true;
    return ok;
  }

  Future<bool> startAdvertisingAuto(String userName) async {
    if (_isAdvertising) return true;
    final ok = await startAdvertising(userName);
    if (ok) _autoStarted = true;
    return ok;
  }

  /// Останавливает только то, что запустил автозапуск.
  Future<void> stopDiscoveryAuto() async {
    if (!_isDiscovering) return;
    await stopAll();
    _autoStarted = false;
  }

  Future<void> stopAdvertisingAuto() => stopDiscoveryAuto();

  Future<void> stopAll() async {
    try {
      debugPrint('SYS// RADAR: stop all (advertise/discover/endpoints)');
      await Nearby().stopAdvertising();
      await Nearby().stopDiscovery();
      await Nearby().stopAllEndpoints();
    } catch (e) {
      debugPrint('SYS// RADAR: stop ERROR: $e');
    } finally {
      discoveredEndpoints.clear();
      connectedEndpoints.clear();
      _isAdvertising = false;
      _isDiscovering = false;
    }
  }
}
