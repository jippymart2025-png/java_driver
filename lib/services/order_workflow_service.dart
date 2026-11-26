// import 'dart:async';
// import 'dart:convert';
//
// import 'package:jippydriver_driver/constant/constant.dart';
// import 'package:jippydriver_driver/constant/send_notification.dart';
// import 'package:jippydriver_driver/models/driver_delivery_charge_model.dart';
// import 'package:jippydriver_driver/models/order_model.dart';
// import 'package:jippydriver_driver/models/user_model.dart';
// import 'package:jippydriver_driver/services/auth_http_client.dart';
// import 'package:jippydriver_driver/services/driver_delivery_charge_service.dart';
// import 'package:jippydriver_driver/services/http_client_service.dart';
// import 'package:jippydriver_driver/utils/app_logger.dart';
// import 'package:jippydriver_driver/utils/common.dart';
// import 'package:jippydriver_driver/utils/fire_store_utils.dart';
//
// /// Result of a driver order-status transition.
// ///
// /// [success] keeps the previous semantics:
// /// * `null` — the backend rate-limited the call (HTTP 429)
// /// * `true` — accepted
// /// * `false` — failed / rejected
// ///
// /// [details] is populated when the backend response also contains the order
// /// details DTO (the accept endpoint may return them directly).
// class OrderWorkflowResult {
//   final bool? success;
//   final dynamic details;
//   final String? errorCode;      // e.g. 'ALREADY_ACCEPTED', 'NO_LOCATION', 'GENERIC'
//   final String? errorMessage;
//
//   const OrderWorkflowResult({
//     this.success,
//     this.details,
//     this.errorCode,
//     this.errorMessage,
//   });
//
//   @override
//   String toString() =>
//       'OrderWorkflowResult(success: $success, errorCode: $errorCode, '
//           'errorMessage: $errorMessage)';
// }
// /// Centralized backend order workflow.
// class OrderWorkflowService {
//   const OrderWorkflowService();
//
//   static const String _acceptOrRejectEndpoint =
//       'driver/acceptOrRejectOrderByDriver';
//
//   /// Updates an order status by outlet and driver. Used for the post-accept
//   /// workflow transitions: `DRIVER_REACHED`, `DRIVER_PICKS_UP` and
//   /// `ORDER_COMPLETED`.
//   static const String _updateOrderStatusEndpoint = 'co/updateOrderStatus';
//
//   static const Duration _workflowTimeout = Duration(seconds: 20);
//
//   /// Builds an absolute API URL from [Constant.baseUrl], supporting both
//   /// `http://host:8084/api/` and `http://host:8084/` formats.
//   static Uri _apiUri(
//     String path, {
//     Map<String, String>? queryParameters,
//   }) {
//     String baseUrl = Constant.baseUrl.trim();
//
//     if (baseUrl.endsWith('/')) {
//       baseUrl = baseUrl.substring(0, baseUrl.length - 1);
//     }
//
//     final String endpoint = baseUrl.endsWith('/api')
//         ? '$baseUrl/$path'
//         : '$baseUrl/api/$path';
//
//     final uri = Uri.parse(endpoint);
//
//     return queryParameters == null
//         ? uri
//         : uri.replace(queryParameters: queryParameters);
//   }
//
//   // ============================================================
//   // ACCEPT ORDER
//   // ============================================================
//
//   static Future<OrderWorkflowResult> acceptOrderBackend({
//     required OrderModel order,
//     required UserModel driverModel,
//   }) async {
//     final orderId = order.id?.toString().trim() ?? '';
//     final driverId = driverModel.id?.toString().trim() ?? '';
//
//     AppLogger.log(
//       'acceptOrderBackend START | orderId=$orderId | driverId=$driverId',
//       tag: 'OrderWorkflow',
//     );
//
//     if (orderId.isEmpty || driverId.isEmpty) {
//       AppLogger.log(
//         'API NOT CALLED: Order ID or Driver ID missing',
//         tag: 'OrderWorkflow',
//       );
//
//       return const OrderWorkflowResult(success: false);
//     }
//
//     try {
//       AppLogger.log(
//         'Calling updateOrderStatusByDriver NOW | '
//             'orderId=$orderId | status=ACCEPT',
//         tag: 'OrderWorkflow',
//       );
//
//       // Actual Java Spring Boot API call.
//       final result = await updateOrderStatusByDriver(
//         orderId: orderId,
//         status: 'ACCEPT',
//         driverModel: driverModel,
//       );
//
//       AppLogger.log(
//         'updateOrderStatusByDriver RESPONSE | '
//             'success=${result.success} | orderId=$orderId',
//         tag: 'OrderWorkflow',
//       );
//
//       if (result.success == null) {
//         AppLogger.log(
//           'API rate limited: $orderId',
//           tag: 'OrderWorkflow',
//         );
//
//         return const OrderWorkflowResult(success: null);
//       }
//
//       if (result.success != true) {
//         AppLogger.log(
//           'API returned failure for order: $orderId',
//           tag: 'OrderWorkflow',
//         );
//
//         return const OrderWorkflowResult(success: false);
//       }
//
//       // Update driver order lists.
//       driverModel.orderRequestData ??= [];
//
//       driverModel.orderRequestData!.removeWhere(
//             (id) => id.toString() == orderId,
//       );
//
//       driverModel.inProgressOrderID ??= [];
//
//       if (!driverModel.inProgressOrderID!.contains(orderId)) {
//         driverModel.inProgressOrderID!.add(orderId);
//       }
//
//       // Update local order.
//       order.status = Constant.driverAccepted;
//       order.driverID = driverId;
//       order.driver = driverModel;
//
//       // These are follow-up operations, not the acceptance API itself.
//       try {
//         await FireStoreUtils.updateUser(driverModel);
//
//         final httpClient = HttpClientService();
//
//         await httpClient.invalidateCache('orders/$orderId');
//         await httpClient.invalidateCache('users/');
//       } catch (e) {
//         AppLogger.log(
//           'Post-accept sync/cache error: $e',
//           tag: 'OrderWorkflow',
//         );
//       }
//
//       AppLogger.log(
//         'Order $orderId successfully accepted by driver $driverId',
//         tag: 'OrderWorkflow',
//       );
//
//       return OrderWorkflowResult(
//         success: true,
//         details: result.details,
//       );
//     } catch (e, stackTrace) {
//       AppLogger.log(
//         'acceptOrderBackend API exception: $e\n$stackTrace',
//         tag: 'OrderWorkflow',
//       );
//
//       rethrow;
//     }
//   }
//   // ============================================================
//   // REJECT ORDER
//   // ============================================================
//
//   static Future<bool?> rejectOrderBackend({
//     required OrderModel order,
//     required UserModel driverModel,
//     String reason = 'Rejected by driver',
//   }) async {
//     final orderId = order.id?.toString().trim() ?? '';
//     final driverId = driverModel.id?.toString().trim() ?? '';
//
//     if (orderId.isEmpty || driverId.isEmpty) {
//       AppLogger.log(
//         'Order ID or Driver ID missing',
//         tag: 'OrderWorkflow',
//       );
//       return false;
//     }
//
//     // Call Java Spring Boot API.
//     final result = await updateOrderStatusByDriver(
//       orderId: orderId,
//       status: 'REJECT',
//       driverModel: driverModel,
//       reason: reason,
//     );
//
//     // Preserve the local order if the API fails.
//     if (result.success != true) {
//       AppLogger.log(
//         'Order $orderId rejection failed',
//         tag: 'OrderWorkflow',
//       );
//       return result.success;
//     }
//
//     // Remove order only after successful backend response.
//     driverModel.orderRequestData?.remove(orderId);
//
//     await FireStoreUtils.updateUser(driverModel);
//
//     // Invalidate cache.
//     final httpClient = HttpClientService();
//
//     await httpClient.invalidateCache('orders/$orderId');
//     await httpClient.invalidateCache('users/');
//
//     AppLogger.log(
//       'Order $orderId successfully rejected by driver $driverId',
//       tag: 'OrderWorkflow',
//     );
//
//     return true;
//   }
//
//   // ============================================================
//   // COMMON ACCEPT / REJECT API
//   // ============================================================
//
//   static Future<OrderWorkflowResult> updateOrderStatusByDriver({
//     required String orderId,
//     required String status,
//     required UserModel driverModel,
//     double? driverLatitude,
//     double? driverLongitude,
//     String? reason,
//   }) async {
//     final id = orderId.trim();
//     final driverId = driverModel.id?.toString().trim() ?? '';
//
//     if (id.isEmpty || driverId.isEmpty) {
//       return const OrderWorkflowResult(success: false);
//     }
//
//     try {
//       // Get driver's current coordinates from available location data.
//       double? latitude = driverLatitude;
//       double? longitude = driverLongitude;
//
//       final driverLocation = driverModel.location;
//
//       if (driverLocation != null) {
//         latitude ??= driverLocation.latitude;
//         longitude ??= driverLocation.longitude;
//       }
//
//       // Fallback to the application's current location.
//       if (latitude == null || longitude == null) {
//         final location = Constant.locationDataFinal;
//
//         if (location != null) {
//           latitude ??= location.latitude;
//           longitude ??= location.longitude;
//         }
//       }
//
//       if (latitude == null || longitude == null) {
//         AppLogger.log(
//           'Driver latitude or longitude unavailable',
//           tag: 'OrderWorkflow',
//         );
//         return const OrderWorkflowResult(success: false);
//       }
//
//       // Prepare query parameters exactly as defined in Swagger.
//       final queryParams = <String, String>{
//         'orderId': id,
//         'driverId': driverId,
//         'status': status,
//         // 'driverLatitude': latitude.toString(),
//         // 'driverLongitude': longitude.toString(),
//         'driverLatitude': "16.3080",
//         'driverLongitude': "80.4490",
//       };
//
//       if (reason != null && reason.trim().isNotEmpty) {
//         queryParams['reason'] = reason.trim();
//       }
//
//       // Support both Constant.baseUrl formats:
//       // http://host:8084/api/
//       // http://host:8084/
//       final uri = _apiUri(
//         _acceptOrRejectEndpoint,
//         queryParameters: queryParams,
//       );
//
//       AppLogger.log(
//         'Calling driver order API: $uri',
//         tag: 'OrderWorkflow',
//       );
//
//       // IMPORTANT: POST request with existing authentication headers.
//       final response = await AuthHttpClient().post(
//         uri,
//         headers: await getHeaders(),
//         timeout: _workflowTimeout,
//       );
//
//       AppLogger.log(
//         'Driver API status: ${response.statusCode}',
//         tag: 'OrderWorkflow',
//       );
//
//       AppLogger.log(
//         'Driver API response: ${response.body}',
//         tag: 'OrderWorkflow',
//       );
//
//       // Rate limit.
//       if (response.statusCode == 429) {
//         return const OrderWorkflowResult(success: null);
//       }
//
//       // HTTP failure.
//       if (response.statusCode < 200 ||
//           response.statusCode >= 300) {
//         AppLogger.log(
//           'API failed: ${response.statusCode} ${response.body}',
//           tag: 'OrderWorkflow',
//         );
//         return const OrderWorkflowResult(success: false);
//       }
//
//       // Some successful endpoints return an empty response.
//       if (response.body.trim().isEmpty) {
//         return const OrderWorkflowResult(success: true);
//       }
//
//       if (response.body.trim().startsWith('<')) {
//         AppLogger.log(
//           'Unexpected HTML response from driver API',
//           tag: 'OrderWorkflow',
//         );
//         return const OrderWorkflowResult(success: false);
//       }
//
//       final decoded = jsonDecode(response.body);
//
//       if (decoded is! Map) {
//         return const OrderWorkflowResult(success: true);
//       }
//
//       final root = Map<String, dynamic>.from(decoded);
//       final details = DriverDeliveryChargeService.parsePayload(
//         root,
//         fallbackOrderId: id,
//       );
//
//       final data = _unwrapWorkflowData(root);
//
//       final statusCode =
//       (data['statusCode'] ?? root['statusCode'] ?? '')
//           .toString()
//           .trim();
//
//       final statusMessage =
//       (data['statusMsg'] ?? root['statusMsg'] ?? '')
//           .toString();
//
//       AppLogger.log(
//         'Backend statusCode: $statusCode, message: $statusMessage',
//         tag: 'OrderWorkflow',
//       );
//
//       return OrderWorkflowResult(
//         success: _isSuccessfulWorkflowStatus(statusCode),
//         details: details,
//       );
//     } on TimeoutException {
//       AppLogger.log(
//         'Driver order API timeout: $id ($status)',
//         tag: 'OrderWorkflow',
//       );
//       return const OrderWorkflowResult(success: false);
//     } catch (e, stackTrace) {
//       AppLogger.log(
//         'Driver order API exception: $e\n$stackTrace',
//         tag: 'OrderWorkflow',
//       );
//       return const OrderWorkflowResult(success: false);
//     }
//   }
//
//   // ============================================================
//   // POST-ACCEPT STATUS API (co/updateOrderStatus)
//   // ============================================================
//
//   /// Updates the order status through `POST /api/co/updateOrderStatus`.
//   ///
//   /// The backend expects a JSON body such as:
//   /// ```json
//   /// {"orderId":"jippy202610232","driverId":1,"orderStatus":"ORDER_COMPLETED","outletId":37}
//   /// ```
//   /// `driverId` and `outletId` are only sent when they are numeric because
//   /// the backend DTO declares them as integers.
//   static Future<bool> updateOrderStatusByOutletAndDriver({
//     required String orderId,
//     required String orderStatus,
//     UserModel? driverModel,
//     String? driverId,
//     String? outletId,
//   }) async {
//     final id = orderId.trim();
//     final status = orderStatus.trim();
//
//     if (id.isEmpty || status.isEmpty) {
//       AppLogger.log(
//         'Order ID or order status missing for co/updateOrderStatus',
//         tag: 'OrderWorkflow',
//       );
//       return false;
//     }
//
//     final resolvedDriverId = driverId?.trim().isNotEmpty == true
//         ? driverId!.trim()
//         : driverModel?.id?.toString().trim() ?? '';
//
//     final body = <String, dynamic>{
//       'orderId': id,
//       'orderStatus': status,
//     };
//
//     final numericDriverId = int.tryParse(resolvedDriverId);
//     if (numericDriverId != null) {
//       body['driverId'] = numericDriverId;
//     }
//
//     final numericOutletId = int.tryParse(outletId?.trim() ?? '');
//     if (numericOutletId != null) {
//       body['outletId'] = numericOutletId;
//     }
//
//     try {
//       final uri = _apiUri(_updateOrderStatusEndpoint);
//       final encodedBody = jsonEncode(body);
//
//       AppLogger.log(
//         'Calling co/updateOrderStatus: $uri body=$encodedBody',
//         tag: 'OrderWorkflow',
//       );
//
//       final response = await AuthHttpClient().put(
//         uri,
//         headers: await getHeaders(),
//         body: encodedBody,
//         timeout: _workflowTimeout,
//       );
//
//       AppLogger.log(
//         'co/updateOrderStatus status: ${response.statusCode}',
//         tag: 'OrderWorkflow',
//       );
//
//       AppLogger.log(
//         'co/updateOrderStatus response: ${response.body}',
//         tag: 'OrderWorkflow',
//       );
//
//       if (response.statusCode == 429) return false;
//
//       if (response.statusCode < 200 || response.statusCode >= 300) {
//         AppLogger.log(
//           'co/updateOrderStatus failed: ${response.statusCode} ${response.body}',
//           tag: 'OrderWorkflow',
//         );
//         return false;
//       }
//
//       if (response.body.trim().isEmpty) return true;
//
//       if (response.body.trim().startsWith('<')) {
//         AppLogger.log(
//           'Unexpected HTML response from co/updateOrderStatus',
//           tag: 'OrderWorkflow',
//         );
//         return false;
//       }
//
//       final decoded = () {
//         try {
//           return jsonDecode(response.body);
//         } catch (_) {
//           return null;
//         }
//       }();
//
//       // Some backends return a plain-text "SUCCESS" instead of JSON.
//       if (decoded == null) {
//         final text = response.body.trim().toLowerCase();
//         return text != 'failed' &&
//             text != 'failure' &&
//             text != 'error';
//       }
//
//       if (decoded is! Map) return true;
//
//       final root = Map<String, dynamic>.from(decoded);
//       final data = _unwrapWorkflowData(root);
//
//       final explicitSuccess = data['success'] ?? root['success'];
//       if (explicitSuccess is bool) return explicitSuccess;
//
//       final statusCode =
//           (data['statusCode'] ?? root['statusCode'] ?? '')
//               .toString()
//               .trim();
//
//       if (statusCode.isEmpty) return true;
//
//       final numericCode = int.tryParse(statusCode);
//       final normalized = statusCode.toLowerCase();
//
//       final isApiFailure = (numericCode != null && numericCode != 200) ||
//           normalized == 'failed' ||
//           normalized == 'failure' ||
//           normalized == 'error';
//
//       return !isApiFailure;
//     } on TimeoutException {
//       AppLogger.log(
//         'co/updateOrderStatus timeout: $id ($status)',
//         tag: 'OrderWorkflow',
//       );
//       return false;
//     } catch (e, stackTrace) {
//       AppLogger.log(
//         'co/updateOrderStatus exception: $e\n$stackTrace',
//         tag: 'OrderWorkflow',
//       );
//       return false;
//     }
//   }
//
//   /// High-level status transition used by the driver UI.
//   ///
//   /// Calls the new `co/updateOrderStatus` endpoint first and falls back to the
//   /// legacy `driver/acceptOrRejectOrderByDriver` endpoint so a transient failure
//   /// in one route does not leave the local UI out of sync with the backend.
//   static Future<bool> updateDriverWorkflowStatus({
//     required String orderId,
//     required String orderStatus,
//     UserModel? driverModel,
//     String? outletId,
//   }) async {
//     final result = await updateOrderStatusByOutletAndDriver(
//       orderId: orderId,
//       orderStatus: orderStatus,
//       driverModel: driverModel,
//       outletId: outletId,
//     );
//
//     if (result) return true;
//
//     final fallbackDriver = driverModel ?? Constant.userModel;
//     if (fallbackDriver == null) return false;
//
//     AppLogger.log(
//       'co/updateOrderStatus failed for $orderId ($orderStatus); '
//       'falling back to driver/acceptOrRejectOrderByDriver',
//       tag: 'OrderWorkflow',
//     );
//
//     final fallback = await updateOrderStatusByDriver(
//       orderId: orderId,
//       status: orderStatus,
//       driverModel: fallbackDriver,
//     );
//
//     return fallback.success == true;
//   }
//
//   // ============================================================
//   // COMPLETE DELIVERY ORDER
//   // ============================================================
//
//   static Future<bool> completeDeliveryOrderBackend({
//     required OrderModel order,
//     required UserModel driverModel,
//   }) async {
//     final orderId = order.id?.toString().trim() ?? '';
//
//     if (orderId.isEmpty) return false;
//
//     order.driverID ??= driverModel.id?.toString();
//
//     final assignedDriverId =
//         order.driverID?.toString().trim() ?? '';
//
//     if (assignedDriverId.isEmpty) return false;
//
//     order.status = Constant.orderCompleted;
//
//     // Update wallet. The legacy `POST restaurant/orders` route is not part of
//     // the Java backend, so the order status/charging APIs above are the only
//     // source of truth.
//     await FireStoreUtils.updateWallateAmount(order);
//
//     // Remove completed order from other drivers.
//     await FireStoreUtils.removeOrderFromOtherDrivers(
//       orderId: orderId,
//       assignedDriverId: assignedDriverId,
//     );
//
//     // Update driver request lists.
//     final userForUpdate = Constant.userModel ?? driverModel;
//
//     userForUpdate.orderRequestData?.remove(orderId);
//     userForUpdate.inProgressOrderID?.remove(orderId);
//
//     // Refresh driver profile.
//     final refreshedUser = await FireStoreUtils.getUserProfile(
//       userForUpdate.id ?? '',
//       forceRefresh: true,
//     );
//
//     if (refreshedUser != null) {
//       Constant.userModel = refreshedUser;
//     }
//
//     // Referral bonus for first completed order.
//     final isFirst = await FireStoreUtils.getFirestOrderOrNOt(order);
//
//     if (isFirst == true) {
//       await FireStoreUtils.updateReferralAmount(order);
//     }
//
//     // Notify customer.
//     String token =
//         order.author?.fcmToken?.toString().trim() ?? '';
//
//     final customerId =
//         order.authorID?.toString() ??
//             order.author?.id?.toString() ??
//             order.author?.firebaseId?.toString() ??
//             '';
//
//     if (customerId.isNotEmpty) {
//       final customer =
//       await FireStoreUtils.getUserProfile(customerId);
//
//       if (customer?.fcmToken?.toString().trim().isNotEmpty == true) {
//         token = customer!.fcmToken!.toString().trim();
//       }
//     }
//
//     if (token.isNotEmpty) {
//       await SendNotification.sendFcmMessage(
//         Constant.driverCompleted,
//         token,
//         {
//           'order_id': order.id,
//           'status': Constant.orderCompleted,
//         },
//       );
//     }
//
//     return true;
//   }
//
//   // ============================================================
//   // RESPONSE HELPERS
//   // ============================================================
//
//   static Map<String, dynamic> _unwrapWorkflowData(
//       Map<String, dynamic> root,
//       ) {
//     final rawData = root['data'];
//
//     if (rawData is Map) {
//       return Map<String, dynamic>.from(rawData);
//     }
//
//     if (rawData is String &&
//         rawData.trim().startsWith('{')) {
//       try {
//         final decoded = jsonDecode(rawData);
//
//         if (decoded is Map) {
//           return Map<String, dynamic>.from(decoded);
//         }
//       } catch (_) {}
//     }
//
//     return root;
//   }
//
//   static bool _isSuccessfulWorkflowStatus(String statusCode) {
//     final normalized = statusCode.trim().toUpperCase();
//
//     if (normalized.isEmpty) return true;
//
//     return normalized == '200' ||
//         normalized == 'SUCCESS' ||
//         normalized == 'OK' ||
//         normalized == 'ACCEPTED';
//   }
// }


import 'dart:async';
import 'dart:convert';

import 'package:jippydriver_driver/constant/constant.dart';
import 'package:jippydriver_driver/constant/send_notification.dart';
import 'package:jippydriver_driver/models/driver_delivery_charge_model.dart';
import 'package:jippydriver_driver/models/order_model.dart';
import 'package:jippydriver_driver/models/user_model.dart';
import 'package:jippydriver_driver/services/auth_http_client.dart';
import 'package:jippydriver_driver/services/driver_delivery_charge_service.dart';
import 'package:jippydriver_driver/services/http_client_service.dart';
import 'package:jippydriver_driver/utils/app_logger.dart';
import 'package:jippydriver_driver/utils/common.dart';
import 'package:jippydriver_driver/utils/fire_store_utils.dart';

/// Result of a driver order-status transition.
class OrderWorkflowResult {
  final bool? success;
  final dynamic details;
  final String? errorCode;
  final String? errorMessage;

  const OrderWorkflowResult({
    this.success,
    this.details,
    this.errorCode,
    this.errorMessage,
  });

  @override
  String toString() =>
      'OrderWorkflowResult(success: $success, errorCode: $errorCode, '
          'errorMessage: $errorMessage)';
}

/// Centralized backend order workflow.
class OrderWorkflowService {
  const OrderWorkflowService();

  static const String _acceptOrRejectEndpoint =
      'driver/acceptOrRejectOrderByDriver';

  static const String _updateOrderStatusEndpoint = 'co/updateOrderStatus';

  static const Duration _workflowTimeout = Duration(seconds: 20);

  /// Statuses that truly need a driver location. REJECT (and any other
  /// status) is allowed to go through without GPS coordinates.
  static const Set<String> _statusesRequiringLocation = {'ACCEPT'};

  static Uri _apiUri(
      String path, {
        Map<String, String>? queryParameters,
      }) {
    String baseUrl = Constant.baseUrl.trim();

    if (baseUrl.endsWith('/')) {
      baseUrl = baseUrl.substring(0, baseUrl.length - 1);
    }

    final String endpoint = baseUrl.endsWith('/api')
        ? '$baseUrl/$path'
        : '$baseUrl/api/$path';

    final uri = Uri.parse(endpoint);

    return queryParameters == null
        ? uri
        : uri.replace(queryParameters: queryParameters);
  }

  // ============================================================
  // ACCEPT ORDER
  // ============================================================

  static Future<OrderWorkflowResult> acceptOrderBackend({
    required OrderModel order,
    required UserModel driverModel,
  }) async {
    final orderId = order.id?.toString().trim() ?? '';
    final driverId = driverModel.id?.toString().trim() ?? '';

    AppLogger.log(
      'acceptOrderBackend START | orderId=$orderId | driverId=$driverId',
      tag: 'OrderWorkflow',
    );

    if (orderId.isEmpty || driverId.isEmpty) {
      AppLogger.log(
        'API NOT CALLED: Order ID or Driver ID missing',
        tag: 'OrderWorkflow',
      );
      return const OrderWorkflowResult(success: false);
    }

    try {
      AppLogger.log(
        'Calling updateOrderStatusByDriver NOW | '
            'orderId=$orderId | status=ACCEPT',
        tag: 'OrderWorkflow',
      );

      final result = await updateOrderStatusByDriver(
        orderId: orderId,
        status: 'ACCEPT',
        driverModel: driverModel,
      );

      AppLogger.log(
        'updateOrderStatusByDriver RESPONSE | '
            'success=${result.success} | orderId=$orderId',
        tag: 'OrderWorkflow',
      );

      if (result.success == null) {
        AppLogger.log('API rate limited: $orderId', tag: 'OrderWorkflow');
        return const OrderWorkflowResult(success: null);
      }

      if (result.success != true) {
        AppLogger.log(
          'API returned failure for order: $orderId',
          tag: 'OrderWorkflow',
        );
        return const OrderWorkflowResult(success: false);
      }

      // Update driver order lists.
      driverModel.orderRequestData ??= [];
      driverModel.orderRequestData!.removeWhere(
            (id) => id.toString() == orderId,
      );

      driverModel.inProgressOrderID ??= [];
      if (!driverModel.inProgressOrderID!.contains(orderId)) {
        driverModel.inProgressOrderID!.add(orderId);
      }

      order.status = Constant.driverAccepted;
      order.driverID = driverId;
      order.driver = driverModel;

      try {
        await FireStoreUtils.updateUser(driverModel);

        final httpClient = HttpClientService();
        await httpClient.invalidateCache('orders/$orderId');
        await httpClient.invalidateCache('users/');
      } catch (e) {
        AppLogger.log(
          'Post-accept sync/cache error: $e',
          tag: 'OrderWorkflow',
        );
      }

      AppLogger.log(
        'Order $orderId successfully accepted by driver $driverId',
        tag: 'OrderWorkflow',
      );

      return OrderWorkflowResult(
        success: true,
        details: result.details,
      );
    } catch (e, stackTrace) {
      AppLogger.log(
        'acceptOrderBackend API exception: $e\n$stackTrace',
        tag: 'OrderWorkflow',
      );
      rethrow;
    }
  }

  // ============================================================
  // REJECT ORDER
  // ============================================================

  static Future<bool?> rejectOrderBackend({
    required OrderModel order,
    required UserModel driverModel,
    String reason = 'Rejected by driver',
  }) async {
    final orderId = order.id?.toString().trim() ?? '';
    final driverId = driverModel.id?.toString().trim() ?? '';

    if (orderId.isEmpty || driverId.isEmpty) {
      AppLogger.log('Order ID or Driver ID missing', tag: 'OrderWorkflow');
      return false;
    }

    final result = await updateOrderStatusByDriver(
      orderId: orderId,
      status: 'REJECT',
      driverModel: driverModel,
      reason: reason,
    );

    if (result.success != true) {
      AppLogger.log(
        'Order $orderId rejection failed',
        tag: 'OrderWorkflow',
      );
      return result.success;
    }

    driverModel.orderRequestData?.remove(orderId);

    await FireStoreUtils.updateUser(driverModel);

    final httpClient = HttpClientService();
    await httpClient.invalidateCache('orders/$orderId');
    await httpClient.invalidateCache('users/');

    AppLogger.log(
      'Order $orderId successfully rejected by driver $driverId',
      tag: 'OrderWorkflow',
    );

    return true;
  }

  // ============================================================
  // COMMON ACCEPT / REJECT API
  // ============================================================

  static Future<OrderWorkflowResult> updateOrderStatusByDriver({
    required String orderId,
    required String status,
    required UserModel driverModel,
    double? driverLatitude,
    double? driverLongitude,
    String? reason,
  }) async {
    final id = orderId.trim();
    final driverId = driverModel.id?.toString().trim() ?? '';
    final normalizedStatus = status.trim().toUpperCase();

    if (id.isEmpty || driverId.isEmpty) {
      return const OrderWorkflowResult(success: false);
    }

    try {
      double? latitude = driverLatitude;
      double? longitude = driverLongitude;

      // Location is only required for statuses that genuinely need it
      // (ACCEPT). REJECT and other statuses must reach the API even
      // without GPS data.
      final requiresLocation =
      _statusesRequiringLocation.contains(normalizedStatus);

      if (requiresLocation) {
        final driverLocation = driverModel.location;
        if (driverLocation != null) {
          latitude ??= driverLocation.latitude;
          longitude ??= driverLocation.longitude;
        }

        if (latitude == null || longitude == null) {
          final location = Constant.locationDataFinal;
          if (location != null) {
            latitude ??= location.latitude;
            longitude ??= location.longitude;
          }
        }

        if (latitude == null || longitude == null) {
          AppLogger.log(
            'Driver location unavailable for $normalizedStatus '
                '(order $id)',
            tag: 'OrderWorkflow',
          );
          return const OrderWorkflowResult(
            success: false,
            errorCode: 'NO_LOCATION',
            errorMessage: 'Driver location unavailable',
          );
        }
      }

      final queryParams = <String, String>{
        'orderId': id,
        'driverId': driverId,
        'status': normalizedStatus,
        // Sent as empty strings when location is not applicable so the
        // backend receives a consistent query shape.
        'driverLatitude': latitude?.toString() ?? '',
        'driverLongitude': longitude?.toString() ?? '',
        // chnages the location

        // 'driverLatitude': "16.3080",
        // 'driverLongitude': "80.4490",
      };

      if (reason != null && reason.trim().isNotEmpty) {
        queryParams['reason'] = reason.trim();
      }

      final uri = _apiUri(
        _acceptOrRejectEndpoint,
        queryParameters: queryParams,
      );

      AppLogger.log('Calling driver order API: $uri', tag: 'OrderWorkflow');

      final response = await AuthHttpClient().post(
        uri,
        headers: await getHeaders(),
        timeout: _workflowTimeout,
      );

      AppLogger.log(
        'Driver API status: ${response.statusCode}',
        tag: 'OrderWorkflow',
      );
      AppLogger.log(
        'Driver API response: ${response.body}',
        tag: 'OrderWorkflow',
      );

      if (response.statusCode == 429) {
        return const OrderWorkflowResult(success: null);
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.log(
          'API failed: ${response.statusCode} ${response.body}',
          tag: 'OrderWorkflow',
        );
        return const OrderWorkflowResult(success: false);
      }

      if (response.body.trim().isEmpty) {
        return const OrderWorkflowResult(success: true);
      }

      if (response.body.trim().startsWith('<')) {
        AppLogger.log(
          'Unexpected HTML response from driver API',
          tag: 'OrderWorkflow',
        );
        return const OrderWorkflowResult(success: false);
      }

      final decoded = jsonDecode(response.body);

      if (decoded is! Map) {
        return const OrderWorkflowResult(success: true);
      }

      final root = Map<String, dynamic>.from(decoded);
      final details = DriverDeliveryChargeService.parsePayload(
        root,
        fallbackOrderId: id,
      );

      final data = _unwrapWorkflowData(root);

      final statusCode =
      (data['statusCode'] ?? root['statusCode'] ?? '').toString().trim();
      final statusMessage =
      (data['statusMsg'] ?? root['statusMsg'] ?? '').toString();

      AppLogger.log(
        'Backend statusCode: $statusCode, message: $statusMessage',
        tag: 'OrderWorkflow',
      );

      return OrderWorkflowResult(
        success: _isSuccessfulWorkflowStatus(statusCode),
        details: details,
      );
    } on TimeoutException {
      AppLogger.log(
        'Driver order API timeout: $id ($normalizedStatus)',
        tag: 'OrderWorkflow',
      );
      return const OrderWorkflowResult(success: false);
    } catch (e, stackTrace) {
      AppLogger.log(
        'Driver order API exception: $e\n$stackTrace',
        tag: 'OrderWorkflow',
      );
      return const OrderWorkflowResult(success: false);
    }
  }

  // ============================================================
  // POST-ACCEPT STATUS API (co/updateOrderStatus)
  // ============================================================

  static Future<bool> updateOrderStatusByOutletAndDriver({
    required String orderId,
    required String orderStatus,
    UserModel? driverModel,
    String? driverId,
    String? outletId,
  }) async {
    final id = orderId.trim();
    final status = orderStatus.trim();

    if (id.isEmpty || status.isEmpty) {
      AppLogger.log(
        'Order ID or order status missing for co/updateOrderStatus',
        tag: 'OrderWorkflow',
      );
      return false;
    }

    final resolvedDriverId = driverId?.trim().isNotEmpty == true
        ? driverId!.trim()
        : driverModel?.id?.toString().trim() ?? '';

    final body = <String, dynamic>{
      'orderId': id,
      'orderStatus': status,
    };

    final numericDriverId = int.tryParse(resolvedDriverId);
    if (numericDriverId != null) {
      body['driverId'] = numericDriverId;
    }

    final numericOutletId = int.tryParse(outletId?.trim() ?? '');
    if (numericOutletId != null) {
      body['outletId'] = numericOutletId;
    }

    try {
      final uri = _apiUri(_updateOrderStatusEndpoint);
      final encodedBody = jsonEncode(body);

      AppLogger.log(
        'Calling co/updateOrderStatus: $uri body=$encodedBody',
        tag: 'OrderWorkflow',
      );

      final response = await AuthHttpClient().put(
        uri,
        headers: await getHeaders(),
        body: encodedBody,
        timeout: _workflowTimeout,
      );

      AppLogger.log(
        'co/updateOrderStatus status: ${response.statusCode}',
        tag: 'OrderWorkflow',
      );
      AppLogger.log(
        'co/updateOrderStatus response: ${response.body}',
        tag: 'OrderWorkflow',
      );

      if (response.statusCode == 429) return false;

      if (response.statusCode < 200 || response.statusCode >= 300) {
        AppLogger.log(
          'co/updateOrderStatus failed: ${response.statusCode} ${response.body}',
          tag: 'OrderWorkflow',
        );
        return false;
      }

      if (response.body.trim().isEmpty) return true;

      if (response.body.trim().startsWith('<')) {
        AppLogger.log(
          'Unexpected HTML response from co/updateOrderStatus',
          tag: 'OrderWorkflow',
        );
        return false;
      }

      final decoded = () {
        try {
          return jsonDecode(response.body);
        } catch (_) {
          return null;
        }
      }();

      if (decoded == null) {
        final text = response.body.trim().toLowerCase();
        return text != 'failed' &&
            text != 'failure' &&
            text != 'error';
      }

      if (decoded is! Map) return true;

      final root = Map<String, dynamic>.from(decoded);
      final data = _unwrapWorkflowData(root);

      final explicitSuccess = data['success'] ?? root['success'];
      if (explicitSuccess is bool) return explicitSuccess;

      final statusCode =
      (data['statusCode'] ?? root['statusCode'] ?? '').toString().trim();

      if (statusCode.isEmpty) return true;

      final numericCode = int.tryParse(statusCode);
      final normalized = statusCode.toLowerCase();

      final isApiFailure = (numericCode != null && numericCode != 200) ||
          normalized == 'failed' ||
          normalized == 'failure' ||
          normalized == 'error';

      return !isApiFailure;
    } on TimeoutException {
      AppLogger.log(
        'co/updateOrderStatus timeout: $id ($status)',
        tag: 'OrderWorkflow',
      );
      return false;
    } catch (e, stackTrace) {
      AppLogger.log(
        'co/updateOrderStatus exception: $e\n$stackTrace',
        tag: 'OrderWorkflow',
      );
      return false;
    }
  }

  static Future<bool> updateDriverWorkflowStatus({
    required String orderId,
    required String orderStatus,
    UserModel? driverModel,
    String? outletId,
  }) async {
    final result = await updateOrderStatusByOutletAndDriver(
      orderId: orderId,
      orderStatus: orderStatus,
      driverModel: driverModel,
      outletId: outletId,
    );

    if (result) return true;

    final fallbackDriver = driverModel ?? Constant.userModel;
    if (fallbackDriver == null) return false;

    AppLogger.log(
      'co/updateOrderStatus failed for $orderId ($orderStatus); '
          'falling back to driver/acceptOrRejectOrderByDriver',
      tag: 'OrderWorkflow',
    );

    final fallback = await updateOrderStatusByDriver(
      orderId: orderId,
      status: orderStatus,
      driverModel: fallbackDriver,
    );

    return fallback.success == true;
  }

  // ============================================================
  // COMPLETE DELIVERY ORDER
  // ============================================================

  static Future<bool> completeDeliveryOrderBackend({
    required OrderModel order,
    required UserModel driverModel,
  }) async {
    final orderId = order.id?.toString().trim() ?? '';

    if (orderId.isEmpty) return false;

    order.driverID ??= driverModel.id?.toString();

    final assignedDriverId = order.driverID?.toString().trim() ?? '';

    if (assignedDriverId.isEmpty) return false;

    order.status = Constant.orderCompleted;

    await FireStoreUtils.updateWallateAmount(order);

    await FireStoreUtils.removeOrderFromOtherDrivers(
      orderId: orderId,
      assignedDriverId: assignedDriverId,
    );

    final userForUpdate = Constant.userModel ?? driverModel;

    userForUpdate.orderRequestData?.remove(orderId);
    userForUpdate.inProgressOrderID?.remove(orderId);

    final refreshedUser = await FireStoreUtils.getUserProfile(
      userForUpdate.id ?? '',
      forceRefresh: true,
    );

    if (refreshedUser != null) {
      Constant.userModel = refreshedUser;
    }

    final isFirst = await FireStoreUtils.getFirestOrderOrNOt(order);

    if (isFirst == true) {
      await FireStoreUtils.updateReferralAmount(order);
    }

    String token = order.author?.fcmToken?.toString().trim() ?? '';

    final customerId = order.authorID?.toString() ??
        order.author?.id?.toString() ??
        order.author?.firebaseId?.toString() ??
        '';

    if (customerId.isNotEmpty) {
      final customer = await FireStoreUtils.getUserProfile(customerId);
      if (customer?.fcmToken?.toString().trim().isNotEmpty == true) {
        token = customer!.fcmToken!.toString().trim();
      }
    }

    if (token.isNotEmpty) {
      await SendNotification.sendFcmMessage(
        Constant.driverCompleted,
        token,
        {
          'order_id': order.id,
          'status': Constant.orderCompleted,
        },
      );
    }

    return true;
  }

  // ============================================================
  // RESPONSE HELPERS
  // ============================================================

  static Map<String, dynamic> _unwrapWorkflowData(
      Map<String, dynamic> root,
      ) {
    final rawData = root['data'];

    if (rawData is Map) {
      return Map<String, dynamic>.from(rawData);
    }

    if (rawData is String && rawData.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawData);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    return root;
  }

  static bool _isSuccessfulWorkflowStatus(String statusCode) {
    final normalized = statusCode.trim().toUpperCase();

    if (normalized.isEmpty) return true;

    return normalized == '200' ||
        normalized == 'SUCCESS' ||
        normalized == 'OK' ||
        normalized == 'ACCEPTED';
  }
}