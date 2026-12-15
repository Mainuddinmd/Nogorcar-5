import {initializeApp} from "firebase-admin/app";

initializeApp();

export {
  registerUser,
  loginUser,
  adminLogin,
  changePassword,
  updateMyProfile,
  deleteMyAccount,
  registerFcmToken,
  unregisterFcmToken,
  logoutAll,
} from "./auth";

export {
  submitGpsApplication,
  submitAuctionApplication,
  onApplicationStatusChanged,
} from "./applications";

export {
  adminSavePublicConfig,
  adminSaveReminderText,
  adminSavePopup,
  adminSendNotice,
  adminApproveGps,
  adminRejectApplication,
  adminListGpsDevices,
  adminRunGps,
  adminSetAuctionStatus,
  adminBlockUser,
  adminResetPassword,
  adminRewardReferral,
  adminCloudinarySign,
} from "./admin";

export {gpsLogin, gpsObjects, gpsProxy} from "./gps";

export {expireGpsApplications, sendExpiryReminders} from "./reminders";
