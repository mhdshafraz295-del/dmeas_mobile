/// Backend-controlled user roles aligned with the future `roles` MySQL table.
///
/// Roles are strictly assigned and verified by the backend. Mobile login
/// supports Civilian and approved Officer accounts; Administrator access
/// belongs exclusively to the React web dashboard.
enum UserRole { civilian, officer, administrator }
