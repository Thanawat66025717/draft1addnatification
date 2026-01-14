import 'dart:async'; // จำเป็นต้องมีบรรทัดนี้
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:vibration/vibration.dart';
import 'services/route_service.dart';
import 'models/bus_model.dart';

class UpBusHomePage extends StatefulWidget {
  const UpBusHomePage({super.key});

  @override
  State<UpBusHomePage> createState() => _UpBusHomePageState();
}

class _UpBusHomePageState extends State<UpBusHomePage> {
  int _selectedRouteIndex = 0;
  int _selectedBottomIndex = 0;
  bool _notifyNearBusStop = false;

  // สำหรับการแจ้งเตือนระยะใกล้
  LatLng? _userPosition;
  List<Bus> _buses = []; // รถทั้งหมด
  Bus? _closestBus; // รถที่ใกล้ที่สุด
  bool _isBusNearby = false;
  bool _hasShownNearbyAlert = false;
  StreamSubscription<Position>? _positionSubscription;
  double? _distanceToBus; // ระยะทางจากรถที่ใกล้ที่สุด (เมตร)

  // Notification Plugin
  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  final MapController _mapController = MapController();
  List<Polyline> _polylines = [];

  final DatabaseReference _gpsRef = FirebaseDatabase.instance.ref("GPS");
  List<Marker> _markers = [];

  // --- [1] เพิ่มตัวแปร Subscription ---
  StreamSubscription? _busSubscription;

  static const LatLng _kUniversity = LatLng(
    19.03011372185138,
    99.89781512200192,
  );

  @override
  void initState() {
    super.initState();
    _initNotifications();
    _listenToBusLocation();
  }

  // --- [2] เพิ่ม dispose เพื่อปิดการทำงานเบื้องหลัง ---
  @override
  void dispose() {
    _busSubscription?.cancel(); // ยกเลิกการดักฟัง Firebase
    _positionSubscription?.cancel(); // ยกเลิกการดักฟังตำแหน่ง
    super.dispose();
  }

  void _listenToBusLocation() {
    _busSubscription = _gpsRef.onValue.listen((event) {
      final data = event.snapshot.value;
      if (!mounted) return;

      List<Bus> buses = [];

      if (data is Map<dynamic, dynamic>) {
        // ตรวจสอบว่าเป็นรถหลายคันหรือคันเดียว
        if (data.containsKey('lat') && data.containsKey('lng')) {
          // โครงสร้างเก่า: GPS/{lat, lng} - รถคันเดียว
          buses.add(Bus.fromFirebase('bus_001', data));
        } else {
          // โครงสร้างใหม่: GPS/{bus_id: {lat, lng, name}, ...} - หลายคัน
          data.forEach((key, value) {
            if (value is Map &&
                value.containsKey('lat') &&
                value.containsKey('lng')) {
              buses.add(Bus.fromFirebase(key.toString(), value));
            }
          });
        }
      }

      if (buses.isEmpty) return;

      // คำนวณระยะทางและหารถที่ใกล้ที่สุด
      _buses = buses;
      _findClosestBusAndUpdateMarkers();
    });
  }

  // หารถที่ใกล้ที่สุดและอัพเดท markers
  void _findClosestBusAndUpdateMarkers() {
    if (_buses.isEmpty) return;

    // คำนวณระยะทางของแต่ละคัน (ใช้เส้นตรงก่อนเพื่อความเร็ว)
    List<Bus> busesWithDistance = [];
    for (var bus in _buses) {
      double distance = _userPosition != null
          ? _calculateDistance(_userPosition!, bus.position)
          : double.infinity;
      busesWithDistance.add(bus.copyWithDistance(distance));
    }

    // เรียงตามระยะทาง หาคันที่ใกล้สุด
    busesWithDistance.sort(
      (a, b) => (a.distanceToUser ?? double.infinity).compareTo(
        b.distanceToUser ?? double.infinity,
      ),
    );

    _closestBus = busesWithDistance.first;

    // เช็คระยะทางรถที่ใกล้สุด
    if (_closestBus != null) {
      _checkBusProximity(_closestBus!.position);
    }

    // สร้าง markers สำหรับทุกคัน
    setState(() {
      _markers = busesWithDistance.map((bus) {
        bool isClosest = bus.id == _closestBus?.id;
        return Marker(
          point: bus.position,
          width: 70,
          height: 70,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: isClosest ? Colors.orange : Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: const [
                    BoxShadow(blurRadius: 2, color: Colors.black26),
                  ],
                ),
                child: Text(
                  bus.name,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: isClosest ? Colors.white : Colors.black,
                  ),
                ),
              ),
              Icon(
                Icons.directions_bus,
                color: isClosest ? Colors.orange : Colors.blue,
                size: 28,
              ),
            ],
          ),
        );
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      endDrawer: _buildEndDrawer(),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            FlutterMap(
                              mapController: _mapController,
                              options: MapOptions(
                                initialCenter: _kUniversity,
                                initialZoom: 16.5,
                              ),
                              children: [
                                TileLayer(
                                  urlTemplate:
                                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                  userAgentPackageName: 'com.upbus.app',
                                ),
                                PolylineLayer(polylines: _polylines),
                                MarkerLayer(markers: _markers),
                              ],
                            ),
                            Positioned(
                              top: 16,
                              right: 16,
                              child: Column(
                                children: [
                                  _floatingMapIcon(
                                    icon: _notifyNearBusStop
                                        ? Icons.notifications_active
                                        : Icons.notifications_none,
                                    onTap: _onNotificationIconTap,
                                  ),
                                  const SizedBox(height: 12),
                                  _floatingMapIcon(
                                    icon: Icons.my_location,
                                    onTap: _goToMyLocation,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // กล่องแจ้งเตือนเมื่อรถใกล้
                  if (_isBusNearby && _notifyNearBusStop)
                    Container(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.orange.shade600,
                            Colors.deepOrange.shade500,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.orange.withOpacity(0.4),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.directions_bus,
                            color: Colors.white,
                            size: 28,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '🚌 รถบัสกำลังมาใกล้คุณ!',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                if (_distanceToBus != null)
                                  Text(
                                    'ระยะห่าง: ${_distanceToBus!.toInt()} เมตร',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.white),
                            onPressed: () {
                              setState(() {
                                _isBusNearby = false;
                              });
                            },
                          ),
                        ],
                      ),
                    ),

                  // ส่วนปุ่มเลือกสถานที่
                  Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: _routeButton(
                            label: 'ภาพรวม',
                            color: Colors.black87,
                            isSelected: _selectedRouteIndex == 0,
                            onPressed: () =>
                                setState(() => _selectedRouteIndex = 0),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _routeButton(
                            label: 'หน้ามอ',
                            color: Colors.blue.shade800,
                            isSelected: _selectedRouteIndex == 1,
                            onPressed: () {
                              setState(() => _selectedRouteIndex = 1);
                              _mapController.move(
                                const LatLng(19.028, 99.895),
                                17,
                              );
                            },
                          ),
                        ),
                        // ... ปุ่มอื่นๆ ...
                        const SizedBox(width: 6),
                        Expanded(
                          child: _routeButton(
                            label: 'หอใน',
                            color: Colors.amber.shade600,
                            isSelected: _selectedRouteIndex == 2,
                            onPressed: () =>
                                setState(() => _selectedRouteIndex = 2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _routeButton(
                            label: 'ICT',
                            color: Colors.red.shade600,
                            isSelected: _selectedRouteIndex == 3,
                            onPressed: () =>
                                setState(() => _selectedRouteIndex = 3),
                          ),
                        ),
                      ],
                    ),
                  ),

                  _buildBottomBar(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- ส่วนฟังก์ชันย่อยอื่นๆ (BottomBar ฯลฯ) คงเดิมตามที่แก้ล่าสุด ---

  // (คัดลอก Widget ย่อยด้านล่างจากโค้ดเดิมของคุณมาใส่ต่อได้เลยครับ)
  // ...

  Widget _routeButton({
    required String label,
    required Color color,
    required bool isSelected,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 46,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          elevation: isSelected ? 6 : 2,
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Container(
      color: const Color(0xFF9C27B0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          const SizedBox(width: 8),
          const Text(
            'UP BUS',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.menu, color: Colors.white),
            onPressed: () => Scaffold.of(context).openEndDrawer(),
          ),
        ],
      ),
    );
  }

  Widget _buildEndDrawer() {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            const ListTile(
              leading: CircleAvatar(child: Icon(Icons.person)),
              title: Text('Profile'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Logout'),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _floatingMapIcon({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: Colors.grey.shade800),
        ),
      ),
    );
  }

  Future<void> _goToMyLocation() async {
    // TODO: Implement go to my location
  }

  // === ฟังก์ชันสำหรับการแจ้งเตือนระยะใกล้ ===

  // ตั้งค่า Notification Plugin
  Future<void> _initNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        );
    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await _notificationsPlugin.initialize(initSettings);
  }

  // แสดง Push Notification
  Future<void> _showBusNotification(double distance) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'bus_nearby_channel',
          'Bus Nearby Notifications',
          channelDescription: 'แจ้งเตือนเมื่อรถบัสเข้าใกล้',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
        );
    const NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: DarwinNotificationDetails(),
    );
    await _notificationsPlugin.show(
      0,
      '🚌 รถบัสกำลังมาใกล้!',
      'ระยะห่างประมาณ ${distance.toInt()} เมตร',
      notificationDetails,
    );
  }

  // คำนวณระยะทางเส้นตรงระหว่าง 2 จุด (เมตร)
  double _calculateDistance(LatLng from, LatLng to) {
    const Distance distance = Distance();
    return distance.as(LengthUnit.Meter, from, to);
  }

  // ตรวจสอบระยะห่างระหว่างรถกับผู้ใช้ (ใช้ระยะตามถนนจริง)
  Future<void> _checkBusProximity(LatLng busPosition) async {
    if (!_notifyNearBusStop || _userPosition == null) return;

    // เก็บ user position ไว้ก่อนเรียก API
    final userPos = _userPosition!;

    // ลองใช้ระยะตามถนนก่อน ถ้า fail ใช้เส้นตรง
    double? roadDistance = await RouteService.getRoadDistance(
      userPos,
      busPosition,
    );

    // เช็คอีกครั้งหลัง async call
    if (!mounted || !_notifyNearBusStop) return;

    double distanceInMeters =
        roadDistance ?? _calculateDistance(userPos, busPosition);

    // อัพเดทระยะทางเสมอ
    if (!mounted) return;
    setState(() {
      _distanceToBus = distanceInMeters;
    });

    if (distanceInMeters <= 500 && !_hasShownNearbyAlert) {
      setState(() {
        _isBusNearby = true;
        _hasShownNearbyAlert = true;
      });

      // สั่น
      _triggerVibration();

      // แสดง Push Notification
      _showBusNotification(distanceInMeters);
    } else if (distanceInMeters > 500) {
      setState(() {
        _isBusNearby = false;
        _hasShownNearbyAlert = false;
      });
    }
  }

  // สั่นเตือน
  Future<void> _triggerVibration() async {
    bool? hasVibrator = await Vibration.hasVibrator();
    if (hasVibrator == true) {
      Vibration.vibrate(duration: 500, amplitude: 128);
    }
  }

  // ตรวจสอบและขอสิทธิ์การเข้าถึงตำแหน่ง
  Future<bool> _checkAndRequestLocationPermission() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showSnackBar('กรุณาเปิด Location Service');
      return false;
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showSnackBar('ไม่ได้รับอนุญาตให้เข้าถึงตำแหน่ง');
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      _showSnackBar('กรุณาเปิดสิทธิ์ตำแหน่งในการตั้งค่า');
      return false;
    }

    return true;
  }

  // เริ่มติดตามตำแหน่งผู้ใช้
  Future<void> _startUserLocationTracking() async {
    // ดึงตำแหน่งปัจจุบันก่อน
    try {
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      setState(() {
        _userPosition = LatLng(position.latitude, position.longitude);
      });

      // ติดตามตำแหน่งแบบ real-time
      _positionSubscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 10, // อัพเดทเมื่อเคลื่อนที่ 10 เมตร
            ),
          ).listen((Position position) {
            if (!mounted) return;
            setState(() {
              _userPosition = LatLng(position.latitude, position.longitude);
            });
            // คำนวณระยะทางรถทั้งหมดใหม่
            _findClosestBusAndUpdateMarkers();
          });
    } catch (e) {
      _showSnackBar('ไม่สามารถดึงตำแหน่งได้: $e');
    }
  }

  // แสดง SnackBar
  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  // จัดการเมื่อกดปุ่มกระดิ่ง
  Future<void> _onNotificationIconTap() async {
    if (!_notifyNearBusStop) {
      // เปิดการแจ้งเตือน
      bool hasPermission = await _checkAndRequestLocationPermission();
      if (hasPermission) {
        setState(() => _notifyNearBusStop = true);
        await _startUserLocationTracking();
        _showSnackBar('เปิดการแจ้งเตือน: จะแจ้งเมื่อรถอยู่ในระยะ 500 เมตร');
      }
    } else {
      // ปิดการแจ้งเตือน
      _positionSubscription?.cancel();
      _positionSubscription = null;
      setState(() {
        _notifyNearBusStop = false;
        _isBusNearby = false;
        _hasShownNearbyAlert = false;
        _userPosition = null;
      });
      _showSnackBar('ปิดการแจ้งเตือน');
    }
  }

  // BottomBar ที่แก้ให้ใช้ Navigator แบบ Named Route แล้ว
  Widget _buildBottomBar() {
    return Container(
      color: const Color(0xFF9C27B0),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: SizedBox(
        height: 70,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _bottomNavItem(0, Icons.location_on, 'Live'),
            _bottomNavItem(1, Icons.directions_bus, 'Stop'),
            _bottomNavItem(2, Icons.map, 'Route'),
            _bottomNavItem(3, Icons.alt_route, 'Plan'),
            _bottomNavItem(4, Icons.feedback, 'Feed'),
          ],
        ),
      ),
    );
  }

  Widget _bottomNavItem(int index, IconData icon, String label) {
    final isSelected = _selectedBottomIndex == index;
    return InkWell(
      onTap: () {
        if (index == _selectedBottomIndex) return;
        switch (index) {
          case 0:
            break;
          case 1:
            Navigator.pushReplacementNamed(context, '/busStop');
            break;
          case 2:
            Navigator.pushReplacementNamed(context, '/route');
            break;
          case 3:
            Navigator.pushReplacementNamed(context, '/plan');
            break;
          case 4:
            Navigator.pushReplacementNamed(context, '/feedback');
            break;
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? Colors.white.withOpacity(0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: isSelected ? 28 : 24),
            Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
