import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class CartItem {
  final String id;
  final String name;
  final double price;
  int quantity;

  CartItem({
    required this.id,
    required this.name,
    required this.price,
    this.quantity = 1,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'price': price,
    'quantity': quantity,
  };

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
    id: json['id'],
    name: json['name'],
    price: (json['price'] as num).toDouble(),
    quantity: json['quantity'],
  );
}

class CartProvider with ChangeNotifier {
  List<CartItem> _items = [];
  List<CartItem> get items => _items;

  String? _userId;
  StreamSubscription<User?>? _authSubscription;

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  CartProvider() {
    // initialize auth listener safely
    initializeAuthListener();
  }

  void initializeAuthListener() {
    _authSubscription = _auth.authStateChanges().listen((User? user) {
      if (user == null) {
        _userId = null;
        _items = [];
        notifyListeners();
      } else {
        _userId = user.uid;
        _fetchCart(); // async fetch cart
      }
    });
  }

  Future<void> _fetchCart() async {
    if (_userId == null) return;

    try {
      final doc = await _firestore.collection('userCarts').doc(_userId).get();
      final List<dynamic> cartData = doc.data()?['cartItems'] ?? [];
      _items = cartData.map((item) => CartItem.fromJson(item)).toList();
    } catch (e) {
      _items = [];
      if (kDebugMode) print("Error fetching cart: $e");
    }
    notifyListeners();
  }

  Future<void> _saveCart() async {
    if (_userId == null) return;
    try {
      final List<Map<String, dynamic>> cartData =
      _items.map((item) => item.toJson()).toList();
      await _firestore
          .collection('userCarts')
          .doc(_userId)
          .set({'cartItems': cartData}, SetOptions(merge: true));
    } catch (e) {
      if (kDebugMode) print("Error saving cart: $e");
    }
  }

  double get subtotal => _items.fold(0, (sum, item) => sum + item.price * item.quantity);
  double get vat => subtotal * 0.12;
  double get totalPriceWithVat => subtotal + vat;
  int get itemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  void addItem(String id, String name, double price, int quantity) {
    if (quantity <= 0) return;
    final index = _items.indexWhere((item) => item.id == id);
    if (index != -1) {
      _items[index].quantity += quantity;
    } else {
      _items.add(CartItem(id: id, name: name, price: price, quantity: quantity));
    }
    _saveCart();
    notifyListeners();
  }

  void updateItemQuantity(String id, int quantity) {
    final index = _items.indexWhere((item) => item.id == id);
    if (index != -1) {
      if (quantity <= 0) {
        _items.removeAt(index);
      } else {
        _items[index].quantity = quantity;
      }
      _saveCart();
      notifyListeners();
    }
  }

  void removeItem(String id) {
    _items.removeWhere((item) => item.id == id);
    _saveCart();
    notifyListeners();
  }

  Future<void> placeOrder() async {
    if (_userId == null || _items.isEmpty) {
      throw Exception('Cart is empty or user is not logged in.');
    }

    try {
      final List<Map<String, dynamic>> cartData =
      _items.map((item) => item.toJson()).toList();

      await _firestore.collection('orders').add({
        'userId': _userId,
        'items': cartData,
        'subtotal': subtotal,
        'vat': vat,
        'totalPrice': totalPriceWithVat,
        'itemCount': itemCount,
        'status': 'Pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      await clearCart(); // clear cart after order
    } catch (e) {
      if (kDebugMode) print("Error placing order: $e");
      throw e;
    }
  }

  Future<void> clearCart() async {
    _items = [];
    if (_userId != null) {
      try {
        await _firestore
            .collection('userCarts')
            .doc(_userId)
            .set({'cartItems': []}, SetOptions(merge: true));
      } catch (e) {
        if (kDebugMode) print("Error clearing cart: $e");
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }
}
