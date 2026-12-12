import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/crop_service.dart';

class CropCalendarTab extends StatefulWidget {
  const CropCalendarTab({super.key});

  @override
  State<CropCalendarTab> createState() => _CropCalendarTabState();
}

class _CropCalendarTabState extends State<CropCalendarTab> {
  late Future<List<CropData>> _cropsFuture;

  @override
  void initState() {
    super.initState();
    _cropsFuture = CropService.loadCrops();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('Crop Calendar', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() {
            _cropsFuture = CropService.loadCrops();
          });
        },
        child: FutureBuilder<List<CropData>>(
          future: _cropsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }
            final crops = snapshot.data ?? [];
            if (crops.isEmpty) {
              return const Center(child: Text('No crop schedules found.'));
            }

            // Group crops by month
            Map<String, List<CropData>> groupedCrops = {};
            for (var crop in crops) {
              String month = DateFormat('MMMM yyyy').format(crop.harvestDate);
              if (!groupedCrops.containsKey(month)) {
                groupedCrops[month] = [];
              }
              groupedCrops[month]!.add(crop);
            }

            var sortedMonths = groupedCrops.keys.toList()
              ..sort((a, b) {
                var format = DateFormat('MMMM yyyy');
                return format.parse(a).compareTo(format.parse(b));
              });

            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: sortedMonths.length,
              itemBuilder: (context, index) {
                String month = sortedMonths[index];
                List<CropData> cropsInMonth = groupedCrops[month]!;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        month,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green),
                      ),
                    ),
                    ...cropsInMonth.map((crop) => _buildCalendarItem(crop)).toList(),
                    const SizedBox(height: 10),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildCalendarItem(CropData crop) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(color: Colors.grey.withOpacity(0.1), spreadRadius: 1, blurRadius: 5),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange[50],
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.calendar_today, color: Colors.orange),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  crop.name,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                Text(
                  'Expected Harvest: ${DateFormat('MMM dd, yyyy').format(crop.harvestDate)}',
                  style: TextStyle(color: Colors.grey[600], fontSize: 13),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green[50],
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    crop.growthStage,
                    style: TextStyle(color: Colors.green[700], fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
    );
  }
}
