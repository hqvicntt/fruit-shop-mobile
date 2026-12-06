import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'revenue_report_screen.dart';

import 'package:flutter_tts/flutter_tts.dart';

import 'dart:async';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

Future<void> main() async {
  // Load the .env file before starting the app
  await dotenv.load(fileName: ".env");

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Cửa Hàng Trái Cây',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const FruitListScreen(),
    );
  }
}

class FruitListScreen extends StatefulWidget {
  const FruitListScreen({super.key});

  @override
  State<FruitListScreen> createState() => _FruitListScreenState();
}

class _FruitListScreenState extends State<FruitListScreen> {
  // Dynamic list to store fruits fetched from Laravel API
  List<dynamic> _fruits = [];

  // Boolean variable to track the loading state
  bool _isLoading = true;

  // Shopping cart dictionary to store fruit id and its selected quantity
  final Map<int, double> _cart = {};

  // List to hold pending orders when customers delay QR payment
  final List<Map<String, dynamic>> _pendingOrders = [];

  // Search query state and controller for instant filtering
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  // Helper function to remove Vietnamese diacritics so "xoai" matches "Xoài"
  String _removeVietnameseAccents(String str) {
    const withDia =
        'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđÀÁẠẢÃÂẦẤẬẨẪĂẰẮẶẲẴÈÉẸẺẼÊỀẾỆỂỄÌÍỊỈĨÒÓỌỎÕÔỒỐỘỔỖƠỜỚỢỞỠÙÚỤỦŨƯỪỨỰỬỮỲÝỴỶỸĐ';
    const withoutDia =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyydAAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';

    String result = str;
    for (int i = 0; i < withDia.length; i++) {
      result = result.replaceAll(withDia[i], withoutDia[i]);
    }
    return result.toLowerCase();
  }

  // Initialize the Text-to-Speech engine
  final FlutterTts _flutterTts = FlutterTts();

  // Function to speak Vietnamese text aloud
  Future<void> _speakVietnamese(String message) async {
    await _flutterTts.setLanguage("vi-VN"); // Set language to Vietnamese
    await _flutterTts.setSpeechRate(0.5); // Normal clear speaking speed
    await _flutterTts.setVolume(1.0); // Maximum volume
    await _flutterTts.setPitch(1.0); // Natural voice pitch
    await _flutterTts.speak(message);
  }

  // Default low-stock threshold is 3.0 kg if not customized
  double _lowStockThreshold = 3.0;

  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  // Initialize local notifications and load saved threshold
  Future<void> _initSettingsAndNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _lowStockThreshold = prefs.getDouble('low_stock_threshold') ?? 3.0;
    });

    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
    );

    await _notificationsPlugin.initialize(settings: initSettings);

    await _notificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  // Trigger a local notification banner when stock drops below threshold
  Future<void> _sendLowStockNotification(
    String fruitName,
    double currentStock,
    double threshold,
  ) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
          'low_stock_channel',
          'Cảnh báo tồn kho',
          channelDescription: 'Thông báo khi trái cây sắp hết hàng',
          importance: Importance.high,
          priority: Priority.high,
        );
    const NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
    );

    await _notificationsPlugin.show(
      id: fruitName.hashCode,
      title: '⚠️ Sắp hết hàng: $fruitName',
      body:
          'Trong kho chỉ còn ${currentStock.toStringAsFixed(1)} kg (Dưới mức ${threshold.toStringAsFixed(1)} kg). Cần nhập thêm!',
      notificationDetails: platformDetails,
    );
  }

  // Dialog for setting custom low-stock warning threshold
  void _openThresholdDialog() {
    final TextEditingController thresholdController = TextEditingController(
      text: _lowStockThreshold == 3.0 ? '' : _lowStockThreshold.toString(),
    );

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text(
            'Cài Đặt Cảnh Báo Hết Hàng',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Nhập số kg tối thiểu. Nếu tồn kho thấp hơn mức này, máy sẽ báo đỏ và gửi thông báo:',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: thresholdController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Mức cảnh báo (kg)',
                  hintText: 'Để trống mặc định là 3 kg',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Hủy', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
              onPressed: () async {
                final double newThreshold =
                    double.tryParse(thresholdController.text.trim()) ?? 3.0;
                final prefs = await SharedPreferences.getInstance();
                await prefs.setDouble('low_stock_threshold', newThreshold);

                setState(() {
                  _lowStockThreshold = newThreshold;
                });
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text(
                'Lưu Cài Đặt',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  // Dialog to set custom low-stock threshold for a specific fruit
  void _openSingleFruitThresholdDialog(Map<String, dynamic> fruit) {
    final currentCustom = fruit['low_stock_threshold'];
    final TextEditingController controller = TextEditingController(
      text: currentCustom != null ? currentCustom.toString() : '',
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Cảnh Báo Riêng: ${fruit['name']}',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.deepOrange,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Để trống nếu muốn áp dụng mức chung ở nút Bánh răng ($_lowStockThreshold kg):',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Mức cảnh báo riêng (kg)',
                hintText: 'VD: 5.0',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange),
            onPressed: () async {
              final String text = controller.text.trim();
              final double? newCustom = text.isEmpty
                  ? null
                  : double.tryParse(text);
              Navigator.pop(context);
              await _updateFruitInBackend(
                fruit['id'],
                fruit['name'],
                fruit['price'],
                (fruit['stock'] as num).toDouble(),
                newCustom,
              );
            },
            child: const Text(
              'Lưu Mức Riêng',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // Dialog to input exact restock kg amount when "Nhập thêm" button is tapped
  void _openCustomRestockDialog(Map<String, dynamic> fruit) {
    final TextEditingController restockController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Nhập Thêm: ${fruit['name']}',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.green,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Tồn kho hiện tại: ${fruit['stock']} kg'),
            const SizedBox(height: 12),
            TextField(
              controller: restockController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Số kg mới lấy về',
                hintText: 'VD: 12.5',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            onPressed: () async {
              final double? addedKg = double.tryParse(
                restockController.text.trim(),
              );
              if (addedKg == null || addedKg <= 0) return;

              final double currentStock = (fruit['stock'] as num).toDouble();
              final double newStock = double.parse(
                (currentStock + addedKg).toStringAsFixed(1),
              );
              final double? customThreshold =
                  fruit['low_stock_threshold'] != null
                  ? (fruit['low_stock_threshold'] as num).toDouble()
                  : null;

              Navigator.pop(context);
              await _updateFruitInBackend(
                fruit['id'],
                fruit['name'],
                fruit['price'],
                newStock,
                customThreshold,
              );
            },
            child: const Text(
              'Cộng Vào Kho',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // Read the computer IP from the .env file, fallback to empty string if not found
  static final String computerIp = dotenv.env['COMPUTER_IP'] ?? '';

  // Function to fetch real-time fruit data from Laravel backend
  Future<void> _fetchFruitsFromBackend() async {
    final String apiUrl =
        'https://$computerIp/api/products'; // Path to product list api

    try {
      // Send a GET request to the Laravel API
      final response = await http.get(Uri.parse(apiUrl));

      // Check if the HTTP status code is 200 OK
      if (response.statusCode == 200) {
        // Decode the JSON string into a Dart Map structure
        final Map<String, dynamic> responseData = json.decode(response.body);

        if (responseData['success'] == true) {
          // Update the state with the real data array from MySQL
          setState(() {
            _fruits = responseData['data'];
            _isLoading = false;
          });
        }
      } else {
        throw Exception('Failed to load data');
      }
    } catch (error) {
      setState(() {
        _isLoading = false;
      });
      // Show an error pop-up if the network connection fails
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Lỗi kết nối mạng: Khởi chạy Laravel Herd chưa? $error',
          ),
        ),
      );
    }
  }

  // Function to send a DELETE request to Laravel backend
  Future<void> _deleteFruitFromBackend(int id) async {
    final String apiUrl = 'https://$computerIp/api/products/$id';

    try {
      final response = await http.delete(Uri.parse(apiUrl));

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseData = json.decode(response.body);

        if (responseData['success'] == true) {
          // Remove the fruit from shopping cart if it was selected
          setState(() {
            _cart.remove(id);
          });

          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Xóa trái cây thành công!')),
          );

          // Refresh the list immediately
          await _fetchFruitsFromBackend();
        }
      } else {
        throw Exception('Không thể xóa sản phẩm trên Server');
      }
    } catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Lỗi khi xóa trái cây: $error')));
    }
  }

  // Function to send a POST request to add a new fruit to MySQL
  Future<void> _addNewFruitToBackend(
    String name,
    int price,
    double stock,
    double? threshold,
  ) async {
    final String apiUrl = 'https://$computerIp/api/products';

    try {
      // Send HTTP POST request with fruit details in JSON format
      final response = await http.post(
        Uri.parse(apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'name': name,
          'price': price,
          'stock': stock,
          'low_stock_threshold': threshold,
        }),
      );

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Thêm trái cây mới thành công!')),
        );
        // Refresh the fruit list immediately
        await _fetchFruitsFromBackend();
      } else {
        throw Exception('Lỗi từ máy chủ: ${response.statusCode}');
      }
    } catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể thêm trái cây: $error')),
      );
    }
  }

  // Function to send a PUT request to update an existing fruit in MySQL
  Future<void> _updateFruitInBackend(
    int id,
    String name,
    int price,
    double stock,
    double? threshold,
  ) async {
    final String apiUrl = 'https://$computerIp/api/products/$id';

    try {
      // Send HTTP PUT request with updated fruit details
      final response = await http.put(
        Uri.parse(apiUrl),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'name': name,
          'price': price,
          'stock': stock,
          'low_stock_threshold': threshold,
        }),
      );

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cập nhật thông tin trái cây thành công!'),
          ),
        );
        // Refresh the fruit list immediately
        await _fetchFruitsFromBackend();
      } else {
        throw Exception('Lỗi từ máy chủ: ${response.statusCode}');
      }
    } catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể cập nhật trái cây: $error')),
      );
    }
  }

  // Function to display a pop-up dialog pre-filled with existing fruit data for editing
  void _openEditFruitDialog(Map<String, dynamic> fruit) {
    // Pre-fill the controllers with the selected fruit's current data
    final TextEditingController nameController = TextEditingController(
      text: fruit['name'],
    );
    final TextEditingController priceController = TextEditingController(
      text: fruit['price'].toString(),
    );
    final TextEditingController stockController = TextEditingController(
      text: fruit['stock'].toString(),
    );

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text(
            'Sửa Thông Tin Trái Cây',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Tên trái cây',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Giá bán mới (đ/kg)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: stockController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Số lượng kho mới (kg)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Hủy', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
              onPressed: () async {
                final String name = nameController.text.trim();
                final int? price = int.tryParse(priceController.text.trim());
                final double? stock = double.tryParse(
                  stockController.text.trim(),
                );

                // Basic input validation
                // Xác thực dữ liệu đầu vào cơ bản
                if (name.isEmpty || price == null || stock == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Vui lòng nhập đúng và đủ thông tin!'),
                    ),
                  );
                  return;
                }

                // Close the dialog and call the update API
                Navigator.of(context).pop();
                await _updateFruitInBackend(
                  fruit['id'],
                  name,
                  price,
                  stock,
                  fruit['low_stock_threshold'] != null
                      ? (fruit['low_stock_threshold'] as num).toDouble()
                      : null,
                );
              },
              child: const Text(
                'Lưu Thay Đổi',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  // Function to display a confirmation dialog before deleting a fruit
  void _confirmDeleteFruit(int id, String name) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text(
            'Xác Nhận Xóa',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red),
          ),
          content: Text(
            'Bạn chắc chắn muốn xóa "$name" khỏi danh sách bán không?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Hủy', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () async {
                // Close the confirmation dialog and call delete API
                Navigator.of(context).pop();
                await _deleteFruitFromBackend(id);
              },
              child: const Text(
                'Xóa Luôn',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  // Function to display a pop-up dialog for adding a new fruit
  void _openAddFruitDialog() {
    final TextEditingController nameController = TextEditingController();
    final TextEditingController priceController = TextEditingController();
    final TextEditingController stockController = TextEditingController();
    final TextEditingController thresholdController = TextEditingController();

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text(
            'Nhập Trái Cây Mới',
            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Tên trái cây (VD: Chôm chôm)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: priceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Giá bán (đ/kg)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: stockController,
                  // Allow decimal numbers like 15.5 kg
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Số lượng nhập kho (kg)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: thresholdController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Mức cảnh báo riêng (kg) - Tùy chọn',
                    hintText:
                        'Bỏ trống sẽ dùng mức chung (${_lowStockThreshold} kg)',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Hủy', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
              onPressed: () async {
                final String name = nameController.text.trim();
                final int? price = int.tryParse(priceController.text.trim());
                final double? stock = double.tryParse(
                  stockController.text.trim(),
                );
                final double? customThreshold = double.tryParse(
                  thresholdController.text.trim(),
                );

                // Basic input validation
                if (name.isEmpty || price == null || stock == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Vui lòng nhập đúng và đủ thông tin!'),
                    ),
                  );
                  return;
                }

                // Close the dialog and call the API
                Navigator.of(context).pop();
                await _addNewFruitToBackend(
                  name,
                  price,
                  stock,
                  customThreshold,
                );
              },
              child: const Text(
                'Lưu Vào Kho',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  // Function to deduct stock quantities AND save the order to MySQL
  Future<void> _processOrderAndDeductStock(
    int totalAmount,
    int cashAmount,
    int transferAmount, {
    Map<int, double>? customCart,
  }) async {
    final Map<int, double> targetCart = customCart ?? _cart;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đang lưu đơn hàng và cập nhật kho...')),
    );

    List<String> summaryItems = [];

    try {
      for (var entry in targetCart.entries) {
        final int fruitId = entry.key;
        final double boughtQuantity = entry.value;

        final fruit = _fruits.firstWhere(
          (item) => item['id'] == fruitId,
          orElse: () => null,
        );

        if (fruit != null) {
          summaryItems.add('${fruit['name']} ($boughtQuantity kg)');
          final double currentStock = (fruit['stock'] as num).toDouble();
          final double newStock = (currentStock - boughtQuantity) < 0
              ? 0.0
              : (currentStock - boughtQuantity);

          final String updateProductUrl =
              'https://$computerIp/api/products/$fruitId';

          await http.put(
            Uri.parse(updateProductUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: json.encode({
              'name': fruit['name'],
              'price': fruit['price'],
              'stock': newStock,
              'low_stock_threshold': fruit['low_stock_threshold'],
            }),
          );

          final double effectiveThreshold = fruit['low_stock_threshold'] != null
              ? (fruit['low_stock_threshold'] as num).toDouble()
              : _lowStockThreshold;

          if (newStock < effectiveThreshold) {
            await _sendLowStockNotification(
              fruit['name'],
              newStock,
              effectiveThreshold,
            );
          }
        }
      }

      final String createOrderUrl = 'https://$computerIp/api/orders';
      final String itemsSummaryText = summaryItems.join(', ');

      await http.post(
        Uri.parse(createOrderUrl),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'total_amount': totalAmount,
          'cash_amount': cashAmount,
          'transfer_amount': transferAmount,
          'items_summary': itemsSummaryText,
        }),
      );

      if (customCart == null) {
        setState(() {
          _cart.clear();
        });
      }
      await _fetchFruitsFromBackend();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu hóa đơn và cập nhật kho thành công!'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi khi cập nhật kho hàng: $error')),
        );
      }
    }
  }

  // Lifecycle method that runs when the screen is first loaded
  @override
  void initState() {
    super.initState();
    _initSettingsAndNotifications();
    _fetchFruitsFromBackend();
  }

  // Calculate the total price of all items currently in the cart
  double _calculateTotalAmount() {
    double total = 0;
    _cart.forEach((fruitId, quantity) {
      final fruit = _fruits.firstWhere(
        (item) => item['id'] == fruitId,
        orElse: () => null,
      );
      if (fruit != null) {
        total += (fruit['price'] as num) * quantity;
      }
    });
    return total;
  }

  // Generate standard VietQR text string for banking apps to decode
  String _generateVietQRString(double amount, String orderCode) {
    // Read bank credentials securely from the .env file
    final String bankId =
        dotenv.env['BANK_ID'] ?? ''; // Bank name (EX: vcb, mbbank, bidv)
    final String accountNo =
        dotenv.env['ACCOUNT_NO'] ?? ''; // Your bank account number
    final String accountName =
        dotenv.env['ACCOUNT_NAME'] ?? ''; // Account holder name

    final int amountInt = amount.toInt();

    return 'https://img.vietqr.io/image/'
        '$bankId-$accountNo-qr_only.png'
        '?amount=$amountInt'
        '&addInfo=${Uri.encodeComponent(orderCode)}'
        '&accountName=${Uri.encodeComponent(accountName)}';
  }

  // Function to open the Checkout Bottom Sheet with cash input & dynamic QR code
  void _openCheckoutSheet({Map<String, dynamic>? pendingOrder}) {
    final bool isResuming = pendingOrder != null;
    final Map<int, double> activeCart = isResuming
        ? Map<int, double>.from(pendingOrder['cart'])
        : Map<int, double>.from(_cart);

    final int totalAmount = isResuming
        ? pendingOrder['totalAmount']
        : _calculateTotalAmount().toInt();

    if (totalAmount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Giỏ hàng đang trống! Vui lòng chọn ký trái cây.'),
        ),
      );
      return;
    }

    // Reuse existing order code if resuming, otherwise generate a new one
    final String orderCode = isResuming
        ? pendingOrder['orderCode']
        : 'SEVQR DH${1000 + Random().nextInt(9000)}';

    final int initialCash = isResuming ? pendingOrder['cashAmount'] : 0;
    final TextEditingController cashController = TextEditingController(
      text: initialCash > 0 ? initialCash.toString() : '',
    );
    int cashAmount = initialCash;
    Timer? pollingTimer;
    bool isProcessingSuccess = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            int transferAmount = totalAmount - cashAmount;
            if (transferAmount < 0) transferAmount = 0;

            final String qrData = _generateVietQRString(
              transferAmount.toDouble(),
              orderCode,
            );

            // Start polling timer if transferAmount > 0 and timer hasn't started
            if (transferAmount > 0 && pollingTimer == null) {
              pollingTimer = Timer.periodic(const Duration(seconds: 3), (
                timer,
              ) async {
                if (isProcessingSuccess) return;

                try {
                  final String checkUrl =
                      'https://$computerIp/api/check-payment?code=$orderCode&amount=$transferAmount';
                  final response = await http.get(Uri.parse(checkUrl));

                  if (response.statusCode == 200) {
                    final data = json.decode(response.body);
                    if (data['paid'] == true && !isProcessingSuccess) {
                      isProcessingSuccess = true;
                      timer.cancel(); // Stop polling

                      // Speak Vietnamese notification aloud
                      await _speakVietnamese(
                        "Đã nhận chuyển khoản thành công $transferAmount đồng",
                      );

                      if (isResuming) {
                        setState(() {
                          _pendingOrders.removeWhere(
                            (o) => o['orderCode'] == orderCode,
                          );
                        });
                      }

                      // Close the bottom sheet automatically
                      if (context.mounted) {
                        Navigator.pop(context);
                      }

                      // Deduct stock and save order to MySQL
                      int actualCashRevenue = cashAmount > totalAmount
                          ? totalAmount
                          : cashAmount;
                      await _processOrderAndDeductStock(
                        totalAmount,
                        actualCashRevenue,
                        transferAmount,
                        customCart: activeCart,
                      );
                    }
                  }
                } catch (e) {
                  // Ignore temporary network errors during polling
                }
              });
            } else if (transferAmount == 0 && pollingTimer != null) {
              pollingTimer?.cancel();
              pollingTimer = null;
            }

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                left: 24,
                right: 24,
                top: 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 50,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'THANH TOÁN ($orderCode)',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tổng hóa đơn: $totalAmount đ',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
                      ),
                    ),
                    const SizedBox(height: 16),

                    TextField(
                      controller: cashController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Tiền mặt khách đưa (đ)',
                        hintText: 'Bỏ trống nếu khách chuyển khoản hết',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.money, color: Colors.green),
                      ),
                      onChanged: (value) {
                        setModalState(() {
                          cashAmount = int.tryParse(value) ?? 0;
                        });
                      },
                    ),
                    const SizedBox(height: 16),

                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Cần chuyển khoản:',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '$transferAmount đ',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (transferAmount > 0) ...[
                      Image.network(
                        qrData,
                        width: 220,
                        height: 220,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(height: 8),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Đang tự động chờ khách quét mã...',
                            style: TextStyle(
                              fontSize: 14,
                              fontStyle: FontStyle.italic,
                              color: Colors.blue,
                            ),
                          ),
                        ],
                      ),
                      // Manual trigger button to verify payment immediately when returning to the app
                      TextButton.icon(
                        onPressed: () async {
                          final String checkUrl =
                              'https://$computerIp/api/check-payment?code=$orderCode&amount=$transferAmount';
                          final response = await http.get(Uri.parse(checkUrl));
                          if (response.statusCode == 200) {
                            final data = json.decode(response.body);
                            if (data['paid'] == true) {
                              pollingTimer?.cancel();
                              await _speakVietnamese(
                                "Đã nhận chuyển khoản thành công $transferAmount đồng",
                              );
                              if (context.mounted) Navigator.pop(context);
                              int actualCashRevenue = cashAmount > totalAmount
                                  ? totalAmount
                                  : cashAmount;
                              await _processOrderAndDeductStock(
                                totalAmount,
                                actualCashRevenue,
                                transferAmount,
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Hệ thống chưa nhận được tiền, vui lòng đợi vài giây...',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.refresh, color: Colors.blue),
                        label: const Text(
                          'Bấm để kiểm tra ngay',
                          style: TextStyle(color: Colors.blue),
                        ),
                      ),
                    ] else ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'Khách đã trả đủ bằng tiền mặt!',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Button to save order to Pending List if customer hasn't transferred yet
                    if (!isResuming && transferAmount > 0) ...[
                      OutlinedButton.icon(
                        onPressed: () {
                          pollingTimer?.cancel();
                          // Build readable summary of items
                          List<String> names = [];
                          activeCart.forEach((id, qty) {
                            final f = _fruits.firstWhere(
                              (item) => item['id'] == id,
                              orElse: () => null,
                            );
                            if (f != null) names.add('${f['name']} ($qty kg)');
                          });

                          setState(() {
                            _pendingOrders.add({
                              'orderCode': orderCode,
                              'cart': activeCart,
                              'totalAmount': totalAmount,
                              'cashAmount': cashAmount,
                              'transferAmount': transferAmount,
                              'summary': names.join(', '),
                              'time': TimeOfDay.now().format(context),
                            });
                            _cart.clear(); // Clear cart so vendor can serve next customer immediately
                          });

                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Đã cất đơn $orderCode vào danh sách chờ!',
                              ),
                              backgroundColor: Colors.orange,
                            ),
                          );
                        },
                        icon: const Icon(
                          Icons.pause_circle_outline,
                          color: Colors.orange,
                        ),
                        label: const Text(
                          'Khách Chưa Chuyển (Lưu Đơn Chờ)',
                          style: TextStyle(
                            color: Colors.orange,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(
                            color: Colors.orange,
                            width: 1.5,
                          ),
                          minimumSize: const Size.fromHeight(46),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    ElevatedButton(
                      onPressed: () async {
                        pollingTimer?.cancel(); // Stop timer if closed manually
                        if (isResuming) {
                          setState(() {
                            _pendingOrders.removeWhere(
                              (o) => o['orderCode'] == orderCode,
                            );
                          });
                        }
                        Navigator.pop(context);
                        int actualCashRevenue = cashAmount > totalAmount
                            ? totalAmount
                            : cashAmount;
                        await _processOrderAndDeductStock(
                          totalAmount,
                          actualCashRevenue,
                          transferAmount,
                          customCart: activeCart,
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        minimumSize: const Size.fromHeight(50),
                      ),
                      child: const Text(
                        'Hoàn Thành & Đóng (Thủ Công)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      // Always cancel the timer when the bottom sheet is dismissed
      pollingTimer?.cancel();
    });
  }

  // Dialog to view and resume pending orders waiting for QR payment
  void _openPendingOrdersDialog() {
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(
              'Đơn Chờ Thanh Toán (${_pendingOrders.length})',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.orange,
              ),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: _pendingOrders.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'Hiện không có đơn hàng nào đang chờ quét mã.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _pendingOrders.length,
                      itemBuilder: (context, index) {
                        final order = _pendingOrders[index];
                        return Card(
                          color: Colors.orange.shade50,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text(
                              '${order['orderCode']} - ${order['transferAmount']} đ',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.red,
                              ),
                            ),
                            subtitle: Text(
                              '${order['summary']}\nLúc: ${order['time']}',
                            ),
                            isThreeLine: true,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.green,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    _openCheckoutSheet(pendingOrder: order);
                                  },
                                  child: const Text(
                                    'Mở QR',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete,
                                    color: Colors.grey,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _pendingOrders.removeAt(index);
                                    });
                                    setDialogState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      ),
    );
  }

  // Dialog to view real-time incoming bank transfers from SePay to prevent fake screenshots
  void _openBankTransactionsDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.account_balance, color: Colors.blue),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tiền Vào Ngân Hàng Thật',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.blue,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            height: 350,
            child: FutureBuilder<http.Response>(
              future: http.get(
                Uri.parse('https://$computerIp/api/bank-transactions'),
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError ||
                    !snapshot.hasData ||
                    snapshot.data!.statusCode != 200) {
                  return const Center(
                    child: Text(
                      'Không thể tải lịch sử giao dịch ngân hàng!',
                      style: TextStyle(color: Colors.red),
                    ),
                  );
                }

                final Map<String, dynamic> body = json.decode(
                  snapshot.data!.body,
                );
                final List<dynamic> transactions = body['data'] ?? [];

                if (transactions.isEmpty) {
                  return const Center(
                    child: Text(
                      'Chưa có giao dịch chuyển khoản nào được ghi nhận.',
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: transactions.length,
                  itemBuilder: (context, index) {
                    final tx = transactions[index];
                    final bool isUsed =
                        tx['is_used'] == 1 || tx['is_used'] == true;

                    // Format UTC timestamp from Laravel to Vietnam local time
                    String timeFormatted = '';
                    if (tx['created_at'] != null) {
                      final DateTime dt = DateTime.parse(tx['created_at'])
                          .toLocal();
                      timeFormatted =
                          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} - ${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
                    }

                    return Card(
                      color: isUsed
                          ? Colors.grey.shade100
                          : Colors.blue.shade50,
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isUsed ? Colors.grey : Colors.blue,
                          child: const Icon(
                            Icons.arrow_downward,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          '+ ${tx['amount_in']} đ',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                            fontSize: 16,
                          ),
                        ),
                        subtitle: Text(
                          'ND: ${tx['transaction_content']}\nLúc: $timeFormatted',
                          style: const TextStyle(fontSize: 12),
                        ),
                        isThreeLine: true,
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isUsed
                                ? Colors.grey.shade300
                                : Colors.green.shade100,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            isUsed ? 'Đã chốt đơn' : 'Tiền mới vào',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isUsed
                                  ? Colors.black54
                                  : Colors.green.shade800,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Đóng'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Filter fruits by Vietnamese name (accent-insensitive)
    final List<dynamic> filteredFruits = _fruits.where((fruit) {
      if (_searchQuery.trim().isEmpty) return true;
      final String normalizedName = _removeVietnameseAccents(
        fruit['name'].toString(),
      );
      final String normalizedQuery = _removeVietnameseAccents(
        _searchQuery.trim(),
      );
      return normalizedName.contains(normalizedQuery);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.green,
        title: const Text(
          'Cửa Hàng Trái Cây',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        // Add an icon button on the right side of the AppBar to open Revenue Report
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: const Icon(
                  Icons.pending_actions,
                  color: Colors.white,
                  size: 26,
                ),
                tooltip: 'Danh sách đơn chờ quét mã QR',
                onPressed: _openPendingOrdersDialog,
              ),
              if (_pendingOrders.isNotEmpty)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${_pendingOrders.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(
              Icons.account_balance,
              color: Colors.white,
              size: 25,
            ),
            tooltip: 'Kiểm tra tiền vào ngân hàng thật',
            onPressed: _openBankTransactionsDialog,
          ),
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.white, size: 26),
            tooltip: 'Cài đặt mức cảnh báo hết hàng',
            onPressed: _openThresholdDialog,
          ),
          IconButton(
            icon: const Icon(Icons.add_circle, color: Colors.white, size: 28),
            tooltip: 'Thêm trái cây mới',
            onPressed: _openAddFruitDialog,
          ),
          IconButton(
            icon: const Icon(Icons.bar_chart, color: Colors.white, size: 28),
            tooltip: 'Xem doanh thu hôm nay',
            onPressed: () {
              // Navigate to RevenueReportScreen
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const RevenueReportScreen(),
                ),
              );
            },
          ),
        ],
      ),
      // Display a circular progress bar if data is still loading
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(12.0),
              child: _fruits.isEmpty
                  ? const Center(
                      child: Text(
                        'Kho hàng đang trống. Hãy thêm trái cây trên Web Admin!',
                      ),
                    )
                  : Column(
                      children: [
                        // Instant Search Bar
                        TextField(
                          controller: _searchController,
                          style: const TextStyle(fontSize: 16),
                          decoration: InputDecoration(
                            hintText:
                                'Tìm nhanh tên trái cây (VD: xoai, cam)...',
                            prefixIcon: const Icon(
                              Icons.search,
                              color: Colors.green,
                              size: 26,
                            ),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(
                                      Icons.clear,
                                      color: Colors.grey,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _searchController.clear();
                                        _searchQuery = '';
                                      });
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 16,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: Colors.green.shade300,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: Colors.green.shade300,
                              ),
                            ),
                          ),
                          onChanged: (value) {
                            setState(() {
                              _searchQuery = value;
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: filteredFruits.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Không tìm thấy loại trái cây nào khớp từ khóa!',
                                    style: TextStyle(
                                      fontSize: 16,
                                      color: Colors.grey,
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: filteredFruits.length,
                                  itemBuilder: (context, index) {
                                    final fruit = filteredFruits[index];
                                    final int id = fruit['id'];

                                    final double currentQty = _cart[id] ?? 0.0;
                                    final double stock = (fruit['stock'] as num)
                                        .toDouble();
                                    // Use fruit's custom threshold if set, otherwise fallback to global setting
                                    final double effectiveThreshold =
                                        fruit['low_stock_threshold'] != null
                                        ? (fruit['low_stock_threshold'] as num)
                                              .toDouble()
                                        : _lowStockThreshold;
                                    final bool isLowStock =
                                        stock < effectiveThreshold;

                                    return Card(
                                      elevation: 3,
                                      margin: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      color: isLowStock
                                          ? Colors.red.shade50
                                          : Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        side: BorderSide(
                                          color: isLowStock
                                              ? Colors.red
                                              : Colors.grey.shade300,
                                          width: isLowStock ? 2.0 : 1.0,
                                        ),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12.0),
                                        child: Column(
                                          children: [
                                            if (isLowStock) ...[
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                margin: const EdgeInsets.only(
                                                  bottom: 8,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.red.shade100,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    const Row(
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .warning_amber_rounded,
                                                          color: Colors.red,
                                                          size: 20,
                                                        ),
                                                        SizedBox(width: 4),
                                                        Text(
                                                          'Sắp hết hàng!',
                                                          style: TextStyle(
                                                            color: Colors.red,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    Row(
                                                      children: [
                                                        ElevatedButton.icon(
                                                          onPressed: () =>
                                                              _openCustomRestockDialog(
                                                                fruit,
                                                              ),
                                                          icon: const Icon(
                                                            Icons.add_box,
                                                            color: Colors.white,
                                                            size: 18,
                                                          ),
                                                          label: const Text(
                                                            'Nhập thêm',
                                                            style: TextStyle(
                                                              color:
                                                                  Colors.white,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                            ),
                                                          ),
                                                          style: ElevatedButton.styleFrom(
                                                            backgroundColor:
                                                                Colors.green,
                                                            padding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      12,
                                                                  vertical: 6,
                                                                ),
                                                            minimumSize:
                                                                Size.zero,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                            ListTile(
                                              contentPadding: EdgeInsets.zero,
                                              title: Text(
                                                fruit['name'],
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              subtitle: Text(
                                                'Giá: ${fruit['price']} đ/kg',
                                                style: const TextStyle(
                                                  fontSize: 15,
                                                  color: Colors.red,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              trailing: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'Kho: ${fruit['stock']} kg',
                                                    style: const TextStyle(
                                                      fontSize: 14,
                                                      color: Colors.grey,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  // Edit icon button to open the edit dialog
                                                  IconButton(
                                                    icon: const Icon(
                                                      Icons.edit,
                                                      color: Colors.orange,
                                                      size: 22,
                                                    ),
                                                    tooltip:
                                                        'Sửa giá hoặc số ký',
                                                    onPressed: () =>
                                                        _openEditFruitDialog(
                                                          fruit,
                                                        ),
                                                  ),
                                                  // Delete icon button
                                                  IconButton(
                                                    icon: const Icon(
                                                      Icons.delete,
                                                      color: Colors.red,
                                                      size: 22,
                                                    ),
                                                    tooltip: 'Xóa trái cây này',
                                                    onPressed: () =>
                                                        _confirmDeleteFruit(
                                                          id,
                                                          fruit['name'],
                                                        ),
                                                  ),
                                                  IconButton(
                                                    icon: Icon(
                                                      Icons
                                                          .notifications_active,
                                                      color:
                                                          fruit['low_stock_threshold'] !=
                                                              null
                                                          ? Colors.deepOrange
                                                          : Colors.grey,
                                                      size: 22,
                                                    ),
                                                    tooltip: 'Đặt mức cảnh báo riêng cho quả này',
                                                    onPressed: () =>
                                                        _openSingleFruitThresholdDialog(
                                                          fruit,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Divider(),
                                            // Interactive quantity selector row
                                            Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                const Text(
                                                  'Số lượng mua:',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                                Row(
                                                  children: [
                                                    // Minus button: decrease quantity by 0.1 kg
                                                    IconButton(
                                                      icon: const Icon(
                                                        Icons
                                                            .remove_circle_outline,
                                                        color: Colors.red,
                                                      ),
                                                      onPressed: currentQty > 0
                                                          ? () => setState(() {
                                                              // Round to 1 decimal place to avoid floating-point errors
                                                              double
                                                              updatedQty =
                                                                  double.parse(
                                                                    (currentQty -
                                                                            0.1)
                                                                        .toStringAsFixed(
                                                                          1,
                                                                        ),
                                                                  );
                                                              if (updatedQty <=
                                                                  0.0) {
                                                                _cart.remove(
                                                                  id,
                                                                );
                                                              } else {
                                                                _cart[id] =
                                                                    updatedQty;
                                                              }
                                                            })
                                                          : null,
                                                    ),

                                                    // Display quantity rounded to 1 decimal place
                                                    Text(
                                                      '${currentQty.toStringAsFixed(1)} kg',
                                                      style: const TextStyle(
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),

                                                    // Plus button: increase quantity by 0.1 kg
                                                    IconButton(
                                                      icon: const Icon(
                                                        Icons
                                                            .add_circle_outline,
                                                        color: Colors.green,
                                                      ),
                                                      onPressed:
                                                          currentQty <
                                                              (fruit['stock']
                                                                      as num)
                                                                  .toDouble()
                                                          ? () => setState(() {
                                                              double
                                                              updatedQty =
                                                                  double.parse(
                                                                    (currentQty +
                                                                            0.1)
                                                                        .toStringAsFixed(
                                                                          1,
                                                                        ),
                                                                  );
                                                              // Ensure updated quantity does not exceed stock
                                                              if (updatedQty <=
                                                                  (fruit['stock']
                                                                          as num)
                                                                      .toDouble()) {
                                                                _cart[id] =
                                                                    updatedQty;
                                                              }
                                                            })
                                                          : null,
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
            ),
      bottomNavigationBar: _cart.isEmpty
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.withOpacity(0.3),
                    spreadRadius: 2,
                    blurRadius: 7,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Tổng cộng:',
                        style: TextStyle(fontSize: 14, color: Colors.grey),
                      ),
                      Text(
                        '${_calculateTotalAmount().toInt().toString()} đ',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.red,
                        ),
                      ),
                    ],
                  ),
                  ElevatedButton(
                    onPressed: _openCheckoutSheet,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 12,
                      ),
                    ),
                    child: const Text(
                      'Tạo Mã QR',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
