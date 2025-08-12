import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:permission_handler/permission_handler.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  runApp(VideoSyncApp());
}

class VideoSyncApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(title: 'Video Sync App', home: SplashScreen());
  }
}

class VideoLoopPage extends StatefulWidget {
  @override
  _VideoLoopPageState createState() => _VideoLoopPageState();
}

class _VideoLoopPageState extends State<VideoLoopPage> {
  List<File> localVideos = [];
  int currentIndex = 0;

  VideoPlayerController? _controller1;
  VideoPlayerController? _controller2;
  bool _usingController1 = true;

  bool isLoading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncAndPreparePlayers();
    _timer = Timer.periodic(Duration(seconds: 10), (_) async {
      await _syncWithFirebaseAndUpdatePlayer();
    });
  }

  Future<void> _syncAndPreparePlayers() async {
    setState(() => isLoading = true);
    await _requestPermission();
    await _syncWithFirebaseAndUpdatePlayer();
    await _initializePlayers();
    _startPlayback();
    setState(() => isLoading = false);
  }

  Future<void> _initializePlayers() async {
    if (localVideos.isEmpty) return;

    // Inicializa primeiro controlador com vídeo atual
    _controller1?.dispose();
    _controller1 = VideoPlayerController.file(localVideos[currentIndex]);
    await _controller1!.initialize();
    _controller1!
      ..setLooping(false)
      ..setPlaybackSpeed(.0);

    // Inicializa segundo controlador com próximo vídeo
    int nextIndex = (currentIndex + 1) % localVideos.length;
    _controller2?.dispose();
    _controller2 = VideoPlayerController.file(localVideos[nextIndex]);
    await _controller2!.initialize();
    _controller2!
      ..setLooping(false)
      ..setPlaybackSpeed(1.0);

    _usingController1 = true;
    setState(() {});
  }

  Future<void> _syncWithFirebaseAndUpdatePlayer() async {
    // Seu código atual para sincronizar localVideos com FirebaseStorage (sem alteração)
    final storageRef = FirebaseStorage.instance.ref('videos');
    final ListResult result = await storageRef.listAll();
    final localDir = await getApplicationDocumentsDirectory();
    final videoDir = Directory('${localDir.path}/videos');

    if (!videoDir.existsSync()) {
      videoDir.createSync(recursive: true);
    }

    final existingFiles = videoDir.listSync().whereType<File>().toList();
    final existingNames =
        existingFiles.map((f) => f.uri.pathSegments.last).toSet();
    final firebaseNames = result.items.map((ref) => ref.name).toSet();

    for (final file in existingFiles) {
      final fileName = file.uri.pathSegments.last;
      if (!firebaseNames.contains(fileName)) {
        await file.delete();
        print("Deleted local file: $fileName");
      }
    }

    for (final ref in result.items) {
      final filePath = '${videoDir.path}/${ref.name}';
      final file = File(filePath);
      if (!file.existsSync()) {
        await ref.writeToFile(file);
        print("Downloaded: ${ref.name}");
      }
    }

    final updatedVideos =
        videoDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith(".mp4"))
            .toList();
    updatedVideos.sort((a, b) => a.path.compareTo(b.path));

    bool changed = false;

    if (updatedVideos.length != localVideos.length) {
      changed = true;
    } else {
      for (int i = 0; i < updatedVideos.length; i++) {
        if (updatedVideos[i].path != localVideos[i].path) {
          changed = true;
          break;
        }
      }
    }

    if (changed) {
      localVideos = updatedVideos;

      // Ajusta índice se necessário
      if (localVideos.isEmpty) {
        _controller1?.pause();
        _controller1?.dispose();
        _controller1 = null;
        _controller2?.dispose();
        _controller2 = null;
        currentIndex = 0;
      } else if (currentIndex >= localVideos.length) {
        currentIndex = 0;
      }
    }
  }

  Future<void> _requestPermission() async {
    await Permission.storage.request();
  }

  void _startPlayback() {
    if (_controller1 == null || _controller2 == null) return;

    _usingController1 = true;

    _controller1!.play();
    _controller1!.addListener(_onController1End);
  }

  void _onController1End() {
    if (_controller1!.value.position >= _controller1!.value.duration) {
      _controller1!.removeListener(_onController1End);

      // Atualiza índice e troca para controller2
      currentIndex = (currentIndex + 1) % localVideos.length;
      _usingController1 = false;

      setState(() {});

      _controller2!.play();
      _controller2!.addListener(_onController2End);

      // Pré-carrega próximo vídeo no controller1
      int nextIndex = (currentIndex + 1) % localVideos.length;
      _controller1!.removeListener(_onController1End);
      _controller1!.dispose();
      _controller1 = VideoPlayerController.file(localVideos[nextIndex]);
      _controller1!.initialize().then((_) {
        _controller1!
          ..setLooping(false)
          ..setPlaybackSpeed(1.0);
      });
    }
  }

  void _onController2End() {
    if (_controller2!.value.position >= _controller2!.value.duration) {
      _controller2!.removeListener(_onController2End);

      currentIndex = (currentIndex + 1) % localVideos.length;
      _usingController1 = true;

      setState(() {});

      _controller1!.play();
      _controller1!.addListener(_onController1End);

      // Pré-carrega próximo vídeo no controller2
      int nextIndex = (currentIndex + 1) % localVideos.length;
      _controller2!.removeListener(_onController2End);
      _controller2!.dispose();
      _controller2 = VideoPlayerController.file(localVideos[nextIndex]);
      _controller2!.initialize().then((_) {
        _controller2!
          ..setLooping(false)
          ..setPlaybackSpeed(1.0);
      });
    }
  }

  @override
  void dispose() {
    _controller1?.dispose();
    _controller2?.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Widget _buildVideoPlayer() {
    VideoPlayerController? activeController =
        _usingController1 ? _controller1 : _controller2;

    if (activeController != null && activeController.value.isInitialized) {
      return AspectRatio(
        aspectRatio: activeController.value.aspectRatio,
        child: VideoPlayer(activeController),
      );
    } else {
      return Container(height: 200, color: Colors.black12);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body:
          isLoading
              ? Center(child: CircularProgressIndicator())
              : Center(child: _buildVideoPlayer()),
      floatingActionButton: Visibility(
        visible: false,
        child: FloatingActionButton(
          onPressed: _syncAndPreparePlayers,
          child: Icon(Icons.sync),
          tooltip: 'Atualizar vídeos',
        ),
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  @override
  _SplashScreenState createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _blinkController;

  @override
  void initState() {
    super.initState();

    _blinkController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: 800),
    )..repeat(reverse: true);

    // Espera 5 segundos e navega para a tela principal
    Future.delayed(Duration(seconds: 5), () {
      _blinkController.dispose();
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => VideoLoopPage()));
    });
  }

  @override
  void dispose() {
    _blinkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: Colors.white,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/logo.avif', width: 200, height: 200),
              SizedBox(height: 20),
              FadeTransition(
                opacity: _blinkController,
                child: Text(
                  'VISION Marketing',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: Colors.black,
                  ),
                ),
              ),
              SizedBox(height: 30),
              CircularProgressIndicator(),
              SizedBox(height: 10),
              Text('Loading...'),
            ],
          ),
        ),
      ),
    );
  }
}
