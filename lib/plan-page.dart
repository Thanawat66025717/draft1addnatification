import 'dart:async'; // สำหรับ GoogleMapController
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart'; // [1] เพิ่มแผนที่
import 'package:flutter_polyline_points/flutter_polyline_points.dart'; // [2] ตัวลากเส้น

class PlanPage extends StatefulWidget {
  const PlanPage({super.key});

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  int _selectedBottomIndex = 3;

  String? _selectedSourceId;
  String? _selectedDestinationId;

  // ตัวแปรสำหรับแผนที่
  final Completer<GoogleMapController> _controller = Completer();
  Set<Polyline> _polylines = {}; // เก็บเส้นทาง
  Set<Marker> _markers = {}; // เก็บหมุดต้นทาง-ปลายทาง (แถมให้ครับ จะได้ดูง่าย)

  // พิกัดเริ่มต้น (ม.พะเยา)
  static const CameraPosition _kUniversity = CameraPosition(
    target: LatLng(19.03011372185138, 99.89781512200192),
    zoom: 14.5,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      endDrawer: _buildEndDrawer(),
      backgroundColor: Colors.grey.shade50,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(context),

            // --- ส่วน Input (เลือกต้นทาง/ปลายทาง) ---
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(20),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black12,
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildDropdown(
                    "ต้นทาง (Start)",
                    Icons.my_location,
                    Colors.blue,
                    _selectedSourceId,
                    (val) {
                      setState(() => _selectedSourceId = val);
                    },
                  ),
                  Container(
                    height: 20,
                    padding: const EdgeInsets.only(left: 23),
                    alignment: Alignment.centerLeft,
                    child: Container(width: 2, color: Colors.grey.shade300),
                  ),
                  _buildDropdown(
                    "ปลายทาง (Destination)",
                    Icons.location_on,
                    Colors.red,
                    _selectedDestinationId,
                    (val) {
                      setState(() => _selectedDestinationId = val);
                    },
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 45,
                    child: ElevatedButton.icon(
                      onPressed:
                          _onSearchAndDrawRoute, // <--- เปลี่ยนไปเรียกฟังก์ชันวาดเส้น
                      icon: const Icon(Icons.directions),
                      label: const Text("แสดงเส้นทาง"),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFCE6BFF),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // --- ส่วนแสดงแผนที่ Google Map (แทน List เดิม) ---
            Expanded(
              child: GoogleMap(
                mapType: MapType.normal,
                initialCameraPosition: _kUniversity,
                myLocationEnabled: true,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                polylines: _polylines, // <--- เส้นสีฟ้าจะมาโชว์ตรงนี้
                markers: _markers, // <--- หมุด A และ B
                onMapCreated: (GoogleMapController controller) {
                  _controller.complete(controller);
                },
              ),
            ),

            _buildBottomBar(),
          ],
        ),
      ),
    );
  }

  // --- ฟังก์ชันหลัก: ดึงพิกัดจาก Firebase แล้ววาดเส้น ---
  Future<void> _onSearchAndDrawRoute() async {
    if (_selectedSourceId == null || _selectedDestinationId == null) {
      // ... check error ...
      return;
    }

    LatLng? startCoords = await _getCoordsFromFirebase(_selectedSourceId!);
    LatLng? endCoords = await _getCoordsFromFirebase(_selectedDestinationId!);

    if (startCoords == null || endCoords == null) return;

    // --- [เพิ่ม Logic ดักเส้นทางตรงนี้] ---
    List<PolylineWayPoint> myWayPoints = [];

    // ตัวอย่าง: ถ้า ต้นทางคือ "หน้ามอ" และ ปลายทางคือ "ตึก CE" (สมมติ ID)
    // ให้บังคับวิ่งผ่าน "ถนนหน้าหอสมุด" หรือจุดที่ถูกต้อง เพื่อไม่ให้อ้อม

    myWayPoints.add(PolylineWayPoint(location: "19.029531,99.896758"));

    // หรือถ้าอยากบังคับทุกเส้นทาง ให้วิ่งผ่าน "วงเวียนกลาง" เสมอ ก็ใส่ได้
    // myWayPoints.add(PolylineWayPoint(location: "19.02xxxx,99.89xxxx"));

    // ----------------------------------

    // ส่ง myWayPoints เข้าไป
    await _drawRoute(startCoords, endCoords, wayPoints: myWayPoints);
  }

  // Helper: ดึงพิกัดจาก Firestore
  Future<LatLng?> _getCoordsFromFirebase(String docId) async {
    try {
      var doc = await FirebaseFirestore.instance
          .collection('Bus stop')
          .doc(docId)
          .get();
      if (doc.exists) {
        var data = doc.data() as Map<String, dynamic>;
        // แปลงเป็น double ให้ชัวร์
        double lat = double.parse(data['lat'].toString());
        double lng = double.parse(data['long'].toString());
        return LatLng(lat, lng);
      }
    } catch (e) {
      print("Error fetching coords: $e");
    }
    return null;
  }

  // Helper: วาดเส้นด้วย Google Directions API
  // แก้ไขฟังก์ชันให้รับ wayPoints (จุดผ่าน) เพิ่มเข้ามา
  Future<void> _drawRoute(
    LatLng start,
    LatLng end, {
    required List<PolylineWayPoint> wayPoints,
  }) async {
    PolylinePoints polylinePoints = PolylinePoints();

    // กำหนดจุดดัก (Waypoint) ตรงถนนเมนในมอ (แถววงเวียน/หน้าตึกอธิการ)
    // เพื่อบังคับให้เส้นกราฟิก วิ่งผ่านถนนเส้นนี้เท่านั้น
    List<PolylineWayPoint> myWayPoints = [
      PolylineWayPoint(
        location: "19.029400,99.896200",
      ), // พิกัดวงเวียนกลาง ม.พะเยา
    ];

    PolylineResult result = await polylinePoints.getRouteBetweenCoordinates(
      "AIzaSyD2OjFTwh3uBlTZmm3pQ8P0J5O2Yg7wQyU", // Key ของคุณ
      PointLatLng(start.latitude, start.longitude),
      PointLatLng(end.latitude, end.longitude),
      travelMode: TravelMode.driving,
      wayPoints: myWayPoints, // <--- ใส่บรรทัดนี้เพื่อบังคับเส้นทาง
    );

    if (result.points.isNotEmpty) {
      List<LatLng> polylineCoordinates = [];
      for (var point in result.points) {
        polylineCoordinates.add(LatLng(point.latitude, point.longitude));
      }

      setState(() {
        _polylines.clear();
        _polylines.add(
          Polyline(
            polylineId: const PolylineId("plan_route"),
            color: Colors.blueAccent,
            points: polylineCoordinates,
            width: 5,
          ),
        );

        // อัปเดตหมุด
        _markers.clear();
        _markers.add(
          Marker(
            markerId: const MarkerId("start"),
            position: start,
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueBlue,
            ),
          ),
        );
        _markers.add(
          Marker(
            markerId: const MarkerId("end"),
            position: end,
            icon: BitmapDescriptor.defaultMarkerWithHue(
              BitmapDescriptor.hueRed,
            ),
          ),
        );
      });

      // ซูมกล้อง
      final GoogleMapController controller = await _controller.future;
      LatLngBounds bounds = _boundsFromLatLngList([start, end]);
      controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 50));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ไม่พบเส้นทาง')));
    }
  }

  // Helper: คำนวณกรอบสี่เหลี่ยมเพื่อซูมกล้อง (Bounds)
  LatLngBounds _boundsFromLatLngList(List<LatLng> list) {
    double? x0, x1, y0, y1;
    for (LatLng latLng in list) {
      if (x0 == null) {
        x0 = x1 = latLng.latitude;
        y0 = y1 = latLng.longitude;
      } else {
        if (latLng.latitude > x1!) x1 = latLng.latitude;
        if (latLng.latitude < x0) x0 = latLng.latitude;
        if (latLng.longitude > y1!) y1 = latLng.longitude;
        if (latLng.longitude < y0!) y0 = latLng.longitude;
      }
    }
    return LatLngBounds(
      northeast: LatLng(x1!, y1!),
      southwest: LatLng(x0!, y0!),
    );
  }

  // --- Widgets UI ---
  Widget _buildDropdown(
    String label,
    IconData icon,
    Color color,
    String? val,
    Function(String?) onChange,
  ) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('Bus stop').snapshots(),
      builder: (context, snapshot) {
        List<DropdownMenuItem<String>> items = [];
        if (snapshot.hasData) {
          items = snapshot.data!.docs
              .map(
                (d) => DropdownMenuItem(
                  value: d.id,
                  child: Text((d.data() as Map)['name'] ?? '-'),
                ),
              )
              .toList();
        }
        return Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: val,
              isExpanded: true,
              items: items,
              onChanged: onChange,
              hint: Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Text(label),
                ],
              ),
            ),
          ),
        );
      },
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
            'PLANNER',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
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
            Navigator.pushReplacementNamed(context, '/');
            break;
          case 1:
            Navigator.pushReplacementNamed(context, '/busStop');
            break;
          case 2:
            Navigator.pushReplacementNamed(context, '/route');
            break;
          case 3:
            break;
          case 4:
            Navigator.pushReplacementNamed(context, '/feedback');
            break;
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
