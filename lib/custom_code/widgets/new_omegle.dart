// Automatic FlutterFlow imports
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'index.dart'; // Imports other custom widgets
import '/custom_code/actions/index.dart'; // Imports custom actions
import 'package:flutter/material.dart';
// Begin custom widget code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'dart:math';
import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

class MyColors {
  static const Color primary = Color(0xffCC2EA4);
  static const Color background = Color(0xff1A1F24);
  static const Color grey = Color(0xff1A1F24);
  static const Color lightGrey = Color.fromARGB(255, 210, 210, 210);
  static const Color darkGrey = Color.fromARGB(255, 77, 77, 77);
  static const Color white = Color.fromARGB(255, 255, 255, 255);
  static const Color black = Color.fromARGB(255, 0, 0, 0);
}

class ResponsiveBuilder {
  static const double mobileMaxWidth = 600;
  static const double tabletMaxWidth = 1024;
  static const double desktopMaxWidth = 1440;

  static double _screenWidth() => ScreenUtil().screenWidth;

  static bool isMobile(BuildContext context) {
    return _screenWidth() <= mobileMaxWidth;
  }

  static bool isTablet(BuildContext context) {
    final width = _screenWidth();
    return width > mobileMaxWidth && width <= tabletMaxWidth;
  }

  static bool isDesktop(BuildContext context) {
    final width = _screenWidth();
    return width > tabletMaxWidth && width <= desktopMaxWidth;
  }

  static bool isLargeDesktop(BuildContext context) {
    return _screenWidth() > desktopMaxWidth;
  }
}

class WebSocketService {
  WebSocketChannel? _channel;
  String? _clientId;
  Function(Map<String, dynamic>)? onMessage;
  bool _isConnected = false;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  static const int maxReconnectAttempts = 5;

  String? get clientId => _clientId;
  bool get isConnected => _isConnected;

  Future<void> connect() async {
    if (_isConnected) return;

    try {
      _channel = WebSocketChannel.connect(
        Uri.parse('wss://slaaang-omegle-feature-service.onrender.com'),
      );

      print('Attempting WebSocket connection...');

      await _channel!.ready;
      _isConnected = true;
      _reconnectAttempts = 0;
      print('WebSocket connected successfully');

      _channel!.stream.listen(
        (message) {
          try {
            final data = jsonDecode(message);
            print('Received WebSocket message: $data');
            if (data['type'] == 'welcome') {
              _clientId = data['id'];
            }
            if (onMessage != null) {
              onMessage!(data);
            }
          } catch (e) {
            print('Error processing message: $e');
          }
        },
        onError: (error) {
          print('WebSocket error: $error');
          _handleConnectionError();
        },
        onDone: () {
          print('WebSocket connection closed');
          _handleConnectionError();
        },
        cancelOnError: false,
      );
    } catch (e) {
      print('WebSocket connection failed: $e');
      _handleConnectionError();
      rethrow;
    }
  }

  void _handleConnectionError() {
    _isConnected = false;
    _channel?.sink.close(status.goingAway);
    _channel = null;

    if (_reconnectAttempts < maxReconnectAttempts) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(Duration(seconds: _reconnectAttempts + 1), () {
        _reconnectAttempts++;
        connect();
      });
    }
  }

  void send(Map<String, dynamic> message) {
    if (_channel != null && _isConnected) {
      try {
        message['from'] = _clientId;
        print('Sending WebSocket message: $message');
        _channel!.sink.add(jsonEncode(message));
      } catch (e) {
        print('Error sending message: $e');
      }
    }
  }

  void close() {
    print('Closing WebSocket connection');
    _reconnectTimer?.cancel();
    _channel?.sink.close(status.normalClosure);
    _channel = null;
    _clientId = null;
    _isConnected = false;
    _reconnectAttempts = 0;
  }
}

class NewOmegle extends StatefulWidget {
  const NewOmegle({
    super.key,
    this.width,
    this.height,
  });

  final double? width;
  final double? height;

  @override
  State<NewOmegle> createState() => _NewOmegleState();
}

class _NewOmegleState extends State<NewOmegle> {
  // WebRTC & Media State
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  bool _connected = false;
  final String _sessionId = Random().nextInt(999999999).toString();
  bool _isSearching = false;
  bool _isChatting = false;
  final WebSocketService _wsService = WebSocketService();
  String? _partnerId;
  String? _username;
  bool _isInitiator = false;
  final List<RTCIceCandidate> _iceCandidates = [];

  // UI State
  bool _videoEnabled = true;
  bool _audioEnabled = true;
  bool _remoteVideoEnabled = true;
  bool _isLocalVideoMagnified = false;
  Offset _localVideoPosition = const Offset(20, 80);
  bool _isChatVisible = false;

  // Chat State
  final TextEditingController _chatCtrl = TextEditingController();
  final List<Map<String, dynamic>> _messages = [];
  final ScrollController _chatScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _initRenderers().then((_) => _requestPermissions());
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
  }

  Future<void> _requestPermissions() async {
    await [Permission.camera, Permission.microphone].request();
    await _initializeMedia();
    _setupWebSocket();
  }

  void _setupWebSocket() async {
    try {
      _wsService.onMessage = _handleWebSocketMessage;
      await _wsService.connect();
      if (_wsService.isConnected) {
        _generateUsername();
        _startSearching();
      } else {
        _showSnackBar('Failed to connect to server. Retrying...');
      }
    } catch (e) {
      print('Error setting up WebSocket: $e');
      _showSnackBar('Connection error. Please try again later.');
    }
  }

  Future<void> _initializeMedia() async {
    try {
      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 640},
          'height': {'ideal': 480},
        },
      });
      _localRenderer.srcObject = _localStream;
      setState(() {
        _videoEnabled = true;
        _audioEnabled = true;
      });
    } catch (e) {
      print('Error accessing media devices: $e');
      _showSnackBar('Error accessing camera/microphone');
    }
  }

  Future<void> _initializePeerConnection() async {
    final config = {
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
        {'urls': 'stun:stun2.l.google.com:19302'},
      ],
      'sdpSemantics': 'unified-plan',
    };
    _peerConnection = await createPeerConnection(config);
    _localStream?.getTracks().forEach((track) {
      _peerConnection?.addTrack(track, _localStream!);
    });
    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        setState(() {
          _remoteRenderer.srcObject = event.streams[0];
          _connected = true;
          _remoteVideoEnabled = true;
        });
      }
    };
    _peerConnection!.onIceCandidate = (RTCIceCandidate? candidate) {
      if (candidate != null && _partnerId != null) {
        _wsService.send({
          'type': 'iceCandidate',
          'to': _partnerId,
          'payload': {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        });
      }
    };
    if (_isInitiator) {
      final offer = await _peerConnection!.createOffer();
      await _peerConnection!.setLocalDescription(offer);
      _wsService.send({
        'type': 'offer',
        'to': _partnerId,
        'payload': {'type': offer.type, 'sdp': offer.sdp},
      });
    }
    for (var candidate in _iceCandidates) {
      await _peerConnection?.addCandidate(candidate);
    }
    _iceCandidates.clear();
  }

  void _handleWebSocketMessage(Map<String, dynamic> data) {
    print('Handling WebSocket message: ${data['type']}');
    switch (data['type']) {
      case 'paired':
        setState(() {
          _partnerId = data['partnerId'];
          _isSearching = false;
          _isChatting = true;
          _isInitiator = data['isInitiator'] ?? false;
        });
        _initializePeerConnection();
        break;
      case 'disconnected':
        _handlePeerDisconnection();
        break;
      case 'offer':
        _handleOffer(data['payload']);
        break;
      case 'answer':
        _handleAnswer(data['payload']);
        break;
      case 'iceCandidate':
        _handleIceCandidate(data['payload']);
        break;
      case 'toggleVideo':
        setState(() {
          _remoteVideoEnabled = data['payload']['enabled'];
        });
        break;
      case 'toggleAudio':
        break;
      case 'message':
        if (data['payload'] != null) {
          setState(() {
            _messages.insert(0, {
              'text': data['payload']['text'],
              'from': 'peer',
              'username': data['payload']['username'] ?? 'Stranger',
              'timestamp': DateTime.now().millisecondsSinceEpoch,
            });
          });
        }
        break;
    }
  }

  Future<void> _handleOffer(dynamic offer) async {
    await _peerConnection?.setRemoteDescription(
      RTCSessionDescription(offer['sdp'], offer['type']),
    );
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    _wsService.send({
      'type': 'answer',
      'to': _partnerId,
      'payload': {'type': answer.type, 'sdp': answer.sdp},
    });
  }

  Future<void> _handleAnswer(dynamic answer) async {
    await _peerConnection?.setRemoteDescription(
      RTCSessionDescription(answer['sdp'], answer['type']),
    );
  }

  void _handleIceCandidate(dynamic candidate) {
    final iceCandidate = RTCIceCandidate(
      candidate['candidate'],
      candidate['sdpMid'],
      candidate['sdpMLineIndex'],
    );
    if (_peerConnection != null) {
      _peerConnection!.addCandidate(iceCandidate);
    } else {
      _iceCandidates.add(iceCandidate);
    }
  }

  void _generateUsername() {
    final adjectives = ['Happy', 'Lucky', 'Funny', 'Cool', 'Smart'];
    final nouns = ['Penguin', 'Dolphin', 'Tiger', 'Panda', 'Fox'];
    final random = Random();
    _username =
        '${adjectives[random.nextInt(adjectives.length)]}${nouns[random.nextInt(nouns.length)]}';
  }

  void _startSearching() {
    if (!_wsService.isConnected) {
      _showSnackBar('Not connected to server. Retrying...');
      _setupWebSocket();
      return;
    }
    _wsService.send({
      'type': 'waiting',
      'payload': {
        'videoMode': true,
        'username': _username,
        'sessionId': _sessionId,
      },
    });
    setState(() => _isSearching = true);
  }

  void _handlePeerDisconnection() {
    _cleanup();
    _showSnackBar('Partner disconnected. Finding new partner...');
    _startNewSession();
  }

  Future<void> _cleanup() async {
    if (_peerConnection != null) {
      await _peerConnection!.close();
      _peerConnection = null;
    }
    _remoteRenderer.srcObject = null;
    setState(() {
      _connected = false;
      _isChatting = false;
      _partnerId = null;
      _messages.clear();
      _isChatVisible = false;
    });
  }

  Future<void> _startNewSession() async {
    await _cleanup();
    _startSearching();
  }

  void _skipCurrentPeer() {
    if (_partnerId != null) {
      _wsService.send({'type': 'disconnected', 'to': _partnerId});
    }
    _startNewSession();
  }

  @override
  void dispose() {
    _cleanup();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    _wsService.close();
    _chatCtrl.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  Future<void> _toggleCamera() async {
    if (_localStream == null) return;
    setState(() => _videoEnabled = !_videoEnabled);
    _localStream!.getVideoTracks().forEach((track) {
      track.enabled = _videoEnabled;
    });

    if (_partnerId != null) {
      _wsService.send({
        'type': 'toggleVideo',
        'to': _partnerId,
        'payload': {'enabled': _videoEnabled},
      });
    }
  }

  Future<void> _toggleMicrophone() async {
    if (_localStream == null) return;
    setState(() => _audioEnabled = !_audioEnabled);
    _localStream!.getAudioTracks().forEach((track) {
      track.enabled = _audioEnabled;
    });

    if (_partnerId != null) {
      _wsService.send({
        'type': 'toggleAudio',
        'to': _partnerId,
        'payload': {'enabled': _audioEnabled},
      });
    }
  }

  void _sendMessage(String msg) {
    if (_partnerId == null || msg.trim().isEmpty) return;
    final messageText = msg.trim();
    final messageData = {
      'text': messageText,
      'from': 'me',
      'username': _username ?? 'You',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    };
    _wsService.send({
      'type': 'message',
      'to': _partnerId,
      'payload': {'text': messageText, 'username': _username},
    });
    setState(() => _messages.insert(0, messageData));
    _chatCtrl.clear();
    _chatScrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  void _showSnackBar(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: MyColors.darkGrey,
          content: Text(
            message,
            style: TextStyle(color: MyColors.white, fontSize: 14.sp),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    bool _isMobile = ResponsiveBuilder.isMobile(context);
    bool _isTablet = ResponsiveBuilder.isTablet(context);
    bool _isDesktop = ResponsiveBuilder.isDesktop(context);
    return Container(
      width: widget.width,
      height: widget.height,
      child: Scaffold(
        body: _isDesktop || _isTablet
            ? _buildDesktopLayout()
            : _buildMobileLayout(),
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Stack(
      children: [
        _buildRemoteVideo(),
        _buildDraggableLocalVideo(),
        _buildFloatingControls(),
        _buildChatPanel(),
      ],
    );
  }

  Widget _buildDesktopLayout() {
    return Row(
      children: [
        Expanded(
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(child: _buildRemoteVideo()),
                  Expanded(child: _buildLocalVideo()),
                ],
              ),
              _buildFloatingControls(),
            ],
          ),
        ),
        if (_isChatVisible)
          Container(
            width: 350.w,
            decoration: const BoxDecoration(
              color: MyColors.black,
              border: Border(left: BorderSide(color: MyColors.darkGrey)),
            ),
            child: _chatWidget(),
          ),
      ],
    );
  }

  Widget _buildRemoteVideo() {
    return Container(
      color: MyColors.black,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_connected &&
              _remoteRenderer.srcObject != null &&
              _remoteVideoEnabled)
            RTCVideoView(
              _remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          if (!_connected ||
              _remoteRenderer.srcObject == null ||
              !_remoteVideoEnabled)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    !_remoteVideoEnabled ? Icons.videocam_off : Icons.search,
                    color: MyColors.grey,
                    size: 60.sp,
                  ),
                  SizedBox(height: 16.h),
                  Text(
                    _isSearching
                        ? 'Searching for a partner...'
                        : !_remoteVideoEnabled
                            ? 'Partner\'s camera is off'
                            : 'Connecting...',
                    style: TextStyle(color: MyColors.white, fontSize: 18.sp),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLocalVideo() {
    return GestureDetector(
      onTap: () =>
          setState(() => _isLocalVideoMagnified = !_isLocalVideoMagnified),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: MyColors.grey.withOpacity(0.5), width: 2),
          color: MyColors.black,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10.r),
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (_videoEnabled && _localRenderer.srcObject != null)
                RTCVideoView(
                  _localRenderer,
                  mirror: true,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                )
              else
                Icon(Icons.person, color: MyColors.grey, size: 60.sp),
              Positioned(
                top: 8.h,
                right: 8.w,
                child: InkWell(
                  onTap: _toggleCamera,
                  child: CircleAvatar(
                    radius: 18.r,
                    backgroundColor: Colors.black.withOpacity(0.5),
                    child: Icon(
                      _videoEnabled ? Icons.videocam : Icons.videocam_off,
                      color: MyColors.white,
                      size: 18.sp,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDraggableLocalVideo() {
    final screenSize = MediaQuery.of(context).size;
    final containerWidth = _isLocalVideoMagnified ? 210.w : 140.w;
    final containerHeight = _isLocalVideoMagnified ? 315.h : 210.h;

    return Positioned(
      left: _localVideoPosition.dx,
      top: _localVideoPosition.dy,
      child: Draggable(
        feedback: SizedBox(
          width: containerWidth,
          height: containerHeight,
          child: _buildLocalVideo(),
        ),
        childWhenDragging: Container(),
        onDragEnd: (details) {
          setState(() {
            final newDx = details.offset.dx.clamp(
              0.0,
              screenSize.width - containerWidth,
            );
            final newDy = details.offset.dy.clamp(
              0.0,
              screenSize.height - containerHeight,
            );
            _localVideoPosition = Offset(newDx, newDy);
          });
        },
        child: SizedBox(
          width: containerWidth,
          height: containerHeight,
          child: _buildLocalVideo(),
        ),
      ),
    );
  }

  Widget _buildFloatingControls() {
    return Positioned(
      bottom: 20.h,
      left: 20.w,
      right: 20.w,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 16.w),
        decoration: BoxDecoration(
          color: MyColors.black.withOpacity(0.6),
          borderRadius: BorderRadius.circular(50.r),
          border: Border.all(color: MyColors.darkGrey),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildControlButton(Icons.arrow_back_ios_new, 'Back', () {
              Navigator.of(context).pop();
            }),
            _buildControlButton(
              _audioEnabled ? Icons.mic : Icons.mic_off,
              _audioEnabled ? 'Mute' : 'Unmute',
              _toggleMicrophone,
            ),
            _buildControlButton(
              Icons.chat_bubble,
              'Chat',
              () => setState(() => _isChatVisible = !_isChatVisible),
            ),
            _buildControlButton(Icons.report, 'Report', () {
              _showSnackBar("Reported user.");
            }),
            _buildControlButton(
              Icons.skip_next,
              'Next',
              _skipCurrentPeer,
              isPrimary: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlButton(
    IconData icon,
    String tooltip,
    VoidCallback onPressed, {
    bool isPrimary = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(30.r),
        child: CircleAvatar(
          radius: 24.r,
          backgroundColor: isPrimary ? MyColors.primary : MyColors.darkGrey,
          child: Icon(icon, color: MyColors.white, size: 22.sp),
        ),
      ),
    );
  }

  Widget _buildChatPanel() {
    final screenHeight = MediaQuery.of(context).size.height;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOutCubic,
      bottom: _isChatVisible ? 0 : -(screenHeight),
      left: 0,
      right: 0,
      child: GestureDetector(
        onVerticalDragEnd: (details) {
          if (details.primaryVelocity != null &&
              details.primaryVelocity! > 500) {
            setState(() => _isChatVisible = false);
          }
        },
        child: Container(
          height: screenHeight * 0.6,
          decoration: BoxDecoration(
            color: MyColors.black,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20.r),
              topRight: Radius.circular(20.r),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.5),
                blurRadius: 20,
                spreadRadius: 5,
              ),
            ],
          ),
          child: _chatWidget(),
        ),
      ),
    );
  }

  Widget _chatWidget() {
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 8.h, 8.w, 8.h),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Text(
                "Chat",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: MyColors.white,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  icon: const Icon(Icons.close, color: MyColors.lightGrey),
                  tooltip: 'Close Chat',
                  onPressed: () {
                    setState(() {
                      _isChatVisible = false;
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        const Divider(color: MyColors.darkGrey, height: 1),
        Expanded(
          child: ListView.builder(
            controller: _chatScrollController,
            padding: EdgeInsets.symmetric(horizontal: 12.w),
            reverse: true,
            itemCount: _messages.length,
            itemBuilder: (_, i) {
              final msg = _messages[i];
              final fromMe = msg['from'] == 'me';
              return Align(
                alignment:
                    fromMe ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: EdgeInsets.symmetric(vertical: 4.h),
                  padding: EdgeInsets.symmetric(
                    vertical: 10.h,
                    horizontal: 14.w,
                  ),
                  decoration: BoxDecoration(
                    color: fromMe ? MyColors.primary : MyColors.darkGrey,
                    borderRadius: BorderRadius.circular(18.r),
                  ),
                  child: Column(
                    crossAxisAlignment: fromMe
                        ? CrossAxisAlignment.end
                        : CrossAxisAlignment.start,
                    children: [
                      if (!fromMe)
                        Text(
                          msg['username'] ?? 'Stranger',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12.sp,
                            color: MyColors.lightGrey.withOpacity(0.8),
                          ),
                        ),
                      Text(
                        msg['text'] ?? '',
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: MyColors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: EdgeInsets.all(8.0.w),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatCtrl,
                  style: const TextStyle(color: MyColors.white),
                  decoration: InputDecoration(
                    hintText: 'Type a message...',
                    hintStyle: TextStyle(color: MyColors.grey),
                    filled: true,
                    fillColor: MyColors.darkGrey,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30.r),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 20.w,
                      vertical: 5.h,
                    ),
                  ),
                  onSubmitted: _sendMessage,
                ),
              ),
              SizedBox(width: 8.w),
              IconButton(
                icon: const Icon(Icons.send, color: MyColors.primary),
                onPressed: () => _sendMessage(_chatCtrl.text),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
