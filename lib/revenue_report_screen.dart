import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';

class RevenueReportScreen extends StatefulWidget {
  const RevenueReportScreen({super.key});

  @override
  State<RevenueReportScreen> createState() => _RevenueReportScreenState();
}

class _RevenueReportScreenState extends State<RevenueReportScreen> {
  // Variables to store today's revenue summary
  int _totalRevenue = 0;
  int _totalCash = 0;
  int _totalTransfer = 0;

  int _allTimeRevenue = 0;
  int _allTimeExpense = 0;
  int _netBalance = 0;

  int _totalExpense = 0;
  List<dynamic> _expenses = [];

  // List of orders created today
  List<dynamic> _orders = [];
  bool _isLoading = true;

  // Store the currently selected date (defaults to today)
  DateTime _selectedDate = DateTime.now();

  // Fetch orders, expenses, and net profit summary filtered by the selected date
  Future<void> _fetchTodayReport() async {
    setState(() {
      _isLoading = true;
    });
    // Format DateTime to YYYY-MM-DD string (e.g., "2026-11-13")
    final String formattedDate =
        '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

    final String computerIp = dotenv.env['COMPUTER_IP'] ?? '';
    final String ordersUrl =
        'https://$computerIp/api/orders?date=$formattedDate';
    final String expensesUrl =
        'https://$computerIp/api/expenses?date=$formattedDate';
    final String overallUrl = 'https://$computerIp/api/overall-summary';

    try {
      final ordersResponse = await http.get(Uri.parse(ordersUrl));
      final expensesResponse = await http.get(Uri.parse(expensesUrl));
      final overallResponse = await http.get(Uri.parse(overallUrl));

      if (ordersResponse.statusCode == 200 &&
          expensesResponse.statusCode == 200 &&
          overallResponse.statusCode == 200) {
        final Map<String, dynamic> ordersData = json.decode(
          ordersResponse.body,
        );
        final Map<String, dynamic> expensesData = json.decode(
          expensesResponse.body,
        );

        final overallData = json.decode(overallResponse.body);

        if (ordersData['success'] == true && expensesData['success'] == true) {
          setState(() {
            _totalRevenue = ordersData['summary']['total_revenue'];
            _totalCash = ordersData['summary']['total_cash'];
            _totalTransfer = ordersData['summary']['total_transfer'];
            _orders = ordersData['data'];

            _totalExpense = expensesData['total_expense'];
            _expenses = expensesData['data'];
            _isLoading = false;

            _allTimeRevenue = overallData['all_time_revenue'];
            _allTimeExpense = overallData['all_time_expense'];
            _netBalance = overallData['net_balance'];
          });
        }
      } else {
        throw Exception('Failed to load report data');
      }
    } catch (error) {
      setState(() {
        _isLoading = false;
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Lỗi tải báo cáo: $error')));
      }
    }
  }

  // Open native mobile date picker dialog
  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(), // Cannot pick future dates
    );

    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
      // Fetch report immediately for the newly picked date
      await _fetchTodayReport();
    }
  }

  // Open dialog for vendor to log daily purchase costs / expenses
  void _openAddExpenseDialog() {
    final TextEditingController amountController = TextEditingController();
    final TextEditingController noteController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(
          'Ghi Tiền Vốn Nhập Hàng',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Số tiền đã chi (đ)',
                hintText: 'VD: 300000',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              decoration: const InputDecoration(
                labelText: 'Ghi chú khoản chi',
                hintText: 'VD: Nhập 10kg Xoài, Tiền đá...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            onPressed: () async {
              final int? amount = int.tryParse(amountController.text.trim());
              final String note = noteController.text.trim();
              if (amount == null || amount <= 0 || note.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Vui lòng nhập đủ số tiền và nội dung!'),
                  ),
                );
                return;
              }

              Navigator.pop(context);
              final String domain = dotenv.env['COMPUTER_IP'] ?? '';
              await http.post(
                Uri.parse('https://$domain/api/expenses'),
                headers: {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
                body: json.encode({'amount': amount, 'note': note}),
              );
              await _fetchTodayReport();
            },
            child: const Text(
              'Lưu Khoản Chi',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Delete an expense entry if entered by mistake
  Future<void> _deleteExpense(int id) async {
    final String domain = dotenv.env['COMPUTER_IP'] ?? '';
    await http.delete(Uri.parse('https://$domain/api/expenses/$id'));
    await _fetchTodayReport();
  }

  @override
  void initState() {
    super.initState();
    _fetchTodayReport();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.green,
        foregroundColor: Colors.white,
        title: const Text(
          'Doanh Thu Hôm Nay',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Cumulative Break-Even Tracking Card
                  Card(
                    color: _netBalance >= 0
                        ? Colors.green.shade50
                        : Colors.red.shade50,
                    elevation: 2,
                    margin: const EdgeInsets.only(bottom: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: _netBalance >= 0 ? Colors.green : Colors.red,
                        width: 1.5,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14.0),
                      child: Column(
                        children: [
                          Text(
                            _netBalance >= 0
                                ? '🎉 ĐÃ HOÀN ĐỦ VỐN NHẬP HÀNG'
                                : '⏳ TIẾN ĐỘ HOÀN VỐN TÍCH LŨY',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: _netBalance >= 0
                                  ? Colors.green.shade800
                                  : Colors.red.shade800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _netBalance >= 0
                                ? 'Tiền lời tích lũy: +$_netBalance đ'
                                : 'Còn thiếu: ${_netBalance.abs()} đ nữa mới hoàn vốn',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: _netBalance >= 0
                                  ? Colors.green.shade700
                                  : Colors.red,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Tổng vốn đã chi: $_allTimeExpense đ | Tổng thu: $_allTimeRevenue đ',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Date Picker Bar at the top of the report screen
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.green.shade300),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.calendar_today,
                              color: Colors.green,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Ngày: ${_selectedDate.day.toString().padLeft(2, '0')}/${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.year}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        ElevatedButton(
                          onPressed: () => _selectDate(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                          ),
                          child: const Text(
                            'Chọn ngày',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Summary Card showing Total Revenue, Cash, Transfer, Expense, and Net Profit
                  Card(
                    color: Colors.green.shade50,
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Colors.green, width: 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          const Text(
                            'TỔNG DOANH THU NGÀY',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Colors.green,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$_totalRevenue đ',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: Colors.red,
                            ),
                          ),
                          const Divider(height: 20),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Column(
                                children: [
                                  const Text(
                                    'Tiền mặt',
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$_totalCash đ',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                children: [
                                  const Text(
                                    'Chuyển khoản',
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$_totalTransfer đ',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.blue,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          // Expense & Net Profit Row
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              Column(
                                children: [
                                  const Text(
                                    'Tiền vốn chi ra',
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '- $_totalExpense đ',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.orange,
                                    ),
                                  ),
                                ],
                              ),
                              Column(
                                children: [
                                  const Text(
                                    'Lợi nhuận thực tế',
                                    style: TextStyle(
                                      color: Colors.black87,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${_totalRevenue - _totalExpense} đ',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color:
                                          (_totalRevenue - _totalExpense) >= 0
                                          ? Colors.green.shade800
                                          : Colors.red,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Button to record daily purchase cost / expense
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _openAddExpenseDialog,
                      icon: const Icon(Icons.add_card, color: Colors.white),
                      label: const Text(
                        '+ Ghi Tiền Vốn / Chi Phí Nhập Hàng',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade700,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  // List of Expenses if any exist for the selected date
                  if (_expenses.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'Các khoản chi phí trong ngày:',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Colors.orange,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ListView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _expenses.length,
                      itemBuilder: (context, index) {
                        final exp = _expenses[index];
                        return Card(
                          color: Colors.orange.shade50,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          child: ListTile(
                            leading: const Icon(
                              Icons.money_off,
                              color: Colors.orange,
                            ),
                            title: Text(
                              exp['note'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '- ${exp['amount']} đ',
                                  style: const TextStyle(
                                    color: Colors.red,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.grey,
                                  ),
                                  onPressed: () => _deleteExpense(exp['id']),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],

                  const SizedBox(height: 20),

                  // List of today's orders
                  _orders.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              'Không có đơn hàng nào được ghi nhận trong ngày này.',
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _orders.length,
                          itemBuilder: (context, index) {
                            final order = _orders[index];
                            return Card(
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: Colors.green,
                                  child: Text(
                                    '#${order['id']}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  order['items_summary'] ?? 'Đơn hàng trái cây',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                subtitle: Text(
                                  'Tiền mặt: ${order['cash_amount']}đ | CK: ${order['transfer_amount']}đ',
                                  style: const TextStyle(fontSize: 13),
                                ),
                                trailing: Text(
                                  '${order['total_amount']} đ',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.red,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),
    );
  }
}
