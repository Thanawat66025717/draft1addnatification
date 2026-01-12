import 'dart:async'; // เพิ่ม import นี้สำหรับ Completer
import 'dart:math' as math; // สำหรับคำนวณระยะห่าง
import 'package:flutter/material.dart';
//import 'package:flutter_polyline_points/flutter_polyline_points.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart'; // เพิ่ม import นี้
import 'package:geolocator/geolocator.dart'; // สำหรับดึงตำแหน่งผู้ใช้

class UpBusHomePage extends StatefulWidget {
  const UpBusHomePage({super.key});

  @override
  State<UpBusHomePage> createState() => _UpBusHomePageState();
}

class _UpBusHomePageState extends State<UpBusHomePage> {
  // 0 = หน้ามอ, 1 = หอใน, 2 = ICT
  int _selectedRouteIndex = 0;
  int _selectedBottomIndex = 0;
  bool _notifyNearBusStop = false;

  // ตัวแปรสำหรับระบบแจ้งเตือน
  LatLng? _userLocation; // ตำแหน่งผู้ใช้
  LatLng? _closestBusLocation; // ตำแหน่งรถบัสที่ใกล้ที่สุด
  double? _distanceToBus; // ระยะห่างเป็นเมตร
  String? _notificationMessage; // ข้อความแจ้งเตือน
  Timer? _locationUpdateTimer; // Timer สำหรับ update ตำแหน่ง
  static const double _notificationDistanceM = 500.0; // ระยะแจ้งเตือน 500 เมตร

  // Controller สำหรับสั่งงานแผนที่ (เช่น สั่งให้เลื่อนกล้อง)
  final Completer<GoogleMapController> _controller = Completer();
  Set<Polyline> _polylines = {};
  // ฟังก์ชันสำหรับคำนวณและวาดเส้นทาง

  // กำหนดพิกัดจุดต่างๆ (เผื่อกดปุ่มแล้วให้กล้องเลื่อนไป)
  static const CameraPosition _kUniversity = CameraPosition(
    target: LatLng(19.03011372185138, 99.89781512200192), // พิกัดที่คุณให้มา
    zoom: 16.5,
  );

  // ตำแหน่งรถบัสจำลอง (สำหรับทดสอบ)
  final List<LatLng> _simulatedBusPositions = [
    const LatLng(19.0320, 99.8960), // จุดที่ 1
    const LatLng(19.0310, 99.8970), // จุดที่ 2
    const LatLng(19.0305, 99.8978), // จุดที่ 3 - ใกล้มหาลัย
  ];
  int _currentBusPositionIndex = 0;

  @override
  void dispose() {
    _locationUpdateTimer?.cancel();
    super.dispose();
  }

  // คำนวณระยะห่างแบบเส้นตรงด้วย Haversine formula
  double _calculateDistance(LatLng from, LatLng to) {
    const double earthRadius = 6371000; // รัศมีโลกเป็นเมตร
    final double lat1 = from.latitude * math.pi / 180;
    final double lat2 = to.latitude * math.pi / 180;
    final double deltaLat = (to.latitude - from.latitude) * math.pi / 180;
    final double deltaLng = (to.longitude - from.longitude) * math.pi / 180;

    final double a =
        math.sin(deltaLat / 2) * math.sin(deltaLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(deltaLng / 2) *
            math.sin(deltaLng / 2);
    final double c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

    return earthRadius * c;
  }

  // เริ่มติดตามตำแหน่งและตรวจสอบรถบัส
  Future<void> _startLocationTracking() async {
    // ขอ permission
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        _showMessage('กรุณาอนุญาตการเข้าถึงตำแหน่ง');
        return;
      }
    }

    // ดึงตำแหน่งปัจจุบัน
    try {
      final position = await Geolocator.getCurrentPosition();
      setState(() {
        _userLocation = LatLng(position.latitude, position.longitude);
      });
    } catch (e) {
      // ใช้ตำแหน่งจำลองถ้าไม่สามารถดึงได้
      setState(() {
        _userLocation = const LatLng(19.03011372185138, 99.89781512200192);
      });
    }

    // เริ่ม timer จำลองการเคลื่อนที่ของรถบัส
    _locationUpdateTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      _simulateBusMovement();
      _checkBusProximity();
    });

    // เช็คครั้งแรก
    _checkBusProximity();
  }

  // หยุดติดตาม
  void _stopLocationTracking() {
    _locationUpdateTimer?.cancel();
    _locationUpdateTimer = null;
    setState(() {
      _notificationMessage = null;
      _distanceToBus = null;
      _closestBusLocation = null;
    });
  }

  // จำลองการเคลื่อนที่ของรถบัส
  void _simulateBusMovement() {
    setState(() {
      _currentBusPositionIndex =
          (_currentBusPositionIndex + 1) % _simulatedBusPositions.length;
      _closestBusLocation = _simulatedBusPositions[_currentBusPositionIndex];
    });
  }

  // ตรวจสอบว่ารถบัสใกล้ถึงหรือยัง
  void _checkBusProximity() {
    if (_userLocation == null || _closestBusLocation == null) {
      // ใช้ตำแหน่งจำลอง
      _closestBusLocation = _simulatedBusPositions[_currentBusPositionIndex];
      if (_userLocation == null) {
        _userLocation = const LatLng(19.03011372185138, 99.89781512200192);
      }
    }

    final distance = _calculateDistance(_userLocation!, _closestBusLocation!);

    setState(() {
      _distanceToBus = distance;
      if (distance <= _notificationDistanceM && _notifyNearBusStop) {
        final distanceText = distance < 1000
            ? '${distance.toStringAsFixed(0)} ม.'
            : '${(distance / 1000).toStringAsFixed(1)} กม.';
        final estimatedMinutes = (distance / 200)
            .ceil(); // สมมุติเฉลี่ย 200 ม./นาที
        _notificationMessage =
            '🚌 รถบัสจะถึงในอีก $estimatedMinutes นาที ($distanceText)';
      } else if (distance > _notificationDistanceM) {
        _notificationMessage = null;
      }
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  // สร้าง widget แสดงแจ้งเตือน
  Widget _buildNotificationBanner() {
    if (!_notifyNearBusStop || _notificationMessage == null) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.purple.shade600, Colors.purple.shade400],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.purple.withOpacity(0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(Icons.notifications_active, color: Colors.white, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _notificationMessage!,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white70, size: 20),
            onPressed: () => setState(() => _notificationMessage = null),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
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
                  // --- ส่วนแสดงแผนที่ Google Map (แทนรูปภาพเดิม) ---
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // 1. Google Map
                            GoogleMap(
                              mapType:
                                  MapType.normal, // หรือเลือก satellite, hybrid
                              initialCameraPosition: _kUniversity,
                              myLocationEnabled: true,
                              myLocationButtonEnabled:
                                  false, // ปิดปุ่มเดิม เพราะเราทำปุ่มลอยเองด้านขวา
                              zoomControlsEnabled:
                                  false, // ปิดปุ่ม +/- ของ google เพื่อความสวยงาม
                              polylines: _polylines,
                              onMapCreated: (GoogleMapController controller) {
                                _controller.complete(controller);
                              },
                              // ถ้าอยากใส่ Marker ป้ายรถเมล์ ให้เพิ่ม property markers: ... ตรงนี้
                            ),

                            // 2. ปุ่มไอคอนลอย (กระดิ่ง/ตำแหน่ง) ทับบนแผนที่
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
                                    icon: Icons
                                        .my_location, // เปลี่ยนไอคอนเป็นเป้าเล็ง
                                    onTap:
                                        _goToMyLocation, // กดแล้วไปหาตำแหน่งเรา
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // --- แสดงแจ้งเตือนเมื่อรถใกล้ถึง ---
                  _buildNotificationBanner(),

                  // --- ส่วนปุ่มเลือกสถานที่ (4 ปุ่ม) ---
                  // (อนาคตสามารถเขียนโค้ดให้กดปุ่มแล้วกล้องเลื่อนไปจุดนั้นๆ ได้)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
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
                            onPressed: () =>
                                setState(() => _selectedRouteIndex = 1),
                          ),
                        ),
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

  // ฟังก์ชันขยับกล้องไปหาตำแหน่งปัจจุบัน (ใช้คู่กับปุ่ม myLocation)
  Future<void> _goToMyLocation() async {
    // ต้อง implement การหาพิกัดจริงด้วย geolocator หรือใช้ฟังก์ชันของ GoogleMapController
    // เบื้องต้น GoogleMap จะจัดการแสดงจุดสีฟ้าให้ถ้าเปิด myLocationEnabled: true
    print("กดปุ่มระบุตำแหน่ง");
  }

  // --- Widgets ย่อยคงเดิม ---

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
              letterSpacing: 1.5,
            ),
          ),
          const Spacer(),
          Builder(
            builder: (ctx) => IconButton(
              icon: const Icon(Icons.menu, color: Colors.white),
              onPressed: () => Scaffold.of(ctx).openEndDrawer(),
            ),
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
              subtitle: Text('ดูและแก้ไขข้อมูลส่วนตัว'),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.settings),
              title: const Text('Setting'),
              onTap: () => Navigator.pop(context),
            ),
            const Spacer(),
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
          maxLines: 1,
        ),
      ),
    );
  }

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
        setState(() => _selectedBottomIndex = index);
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

  Future<void> _onNotificationIconTap() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('การแจ้งเตือนรถใกล้ถึงป้าย'),
        content: Text(
          _notifyNearBusStop
              ? 'ต้องการปิดการแจ้งเตือนหรือไม่?'
              : 'ต้องการรับการแจ้งเตือนเมื่อรถบัสใกล้ถึง (ภายใน 500 ม.) หรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(!_notifyNearBusStop),
            child: Text(
              _notifyNearBusStop ? 'ปิดการแจ้งเตือน' : 'รับการแจ้งเตือน',
            ),
          ),
        ],
      ),
    );
    if (result != null) {
      setState(() => _notifyNearBusStop = result);

      // เริ่ม/หยุดติดตามตำแหน่ง
      if (result) {
        _startLocationTracking();
      } else {
        _stopLocationTracking();
      }

      _showMessage(
        _notifyNearBusStop
            ? 'เปิดการแจ้งเตือนแล้ว - จะแจ้งเมื่อรถใกล้ถึง'
            : 'ปิดการแจ้งเตือนแล้ว',
      );
    }
  }
}
