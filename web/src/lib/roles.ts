export const SUPERVISOR_ROLES = [
  'ADMIN',
  'PLANT_MANAGER',
  'SUPERVISOR',
  'MAINTENANCE_SUPERVISOR',
  'MAINTENANCE_ENGINEER',
  'PRODUCTION_SUPERVISOR',
  'PRODUCTION_ENGINEER',
] as const

export const TECHNICIAN_ROLES = ['TECHNICIAN', 'MAINTENANCE_TECH'] as const

export const PRODUCTION_SCOPED_ROLES = [
  'PRODUCTION_SUPERVISOR',
  'PRODUCTION_ENGINEER',
] as const

export const MAINTENANCE_LEAD_ROLES = [
  'SUPERVISOR',
  'MAINTENANCE_SUPERVISOR',
  'MAINTENANCE_ENGINEER',
] as const

export const DEPARTMENT_REQUIRED_ROLES = [
  'OPERATOR',
  'PRODUCTION_SUPERVISOR',
  'PRODUCTION_ENGINEER',
] as const

// Roles explicitly authorized to use the web dashboard. Keep this aligned
// with the factory role catalog; it also lets known roles in when the catalog
// row is not readable yet.
export const WEB_ACCESS_ROLES = [
  'ADMIN',
  'PLANT_MANAGER',
  'SUPERVISOR',
  'MAINTENANCE_SUPERVISOR',
  'MAINTENANCE_ENGINEER',
  'PRODUCTION_SUPERVISOR',
  'PRODUCTION_ENGINEER',
] as const

export const WEB_ROLE_LABELS: Record<string, string> = {
  ADMIN: 'مدير النظام',
  PLANT_MANAGER: 'مدير المصنع',
  SUPERVISOR: 'مشرف',
  MAINTENANCE_SUPERVISOR: 'مشرف الصيانة',
  MAINTENANCE_ENGINEER: 'مهندس صيانة',
  PRODUCTION_SUPERVISOR: 'مشرف الإنتاج',
  PRODUCTION_ENGINEER: 'مهندس إنتاج',
}

export const WEB_ROLE_LABELS_EN: Record<string, string> = {
  ADMIN: 'System Admin',
  PLANT_MANAGER: 'Plant Manager',
  SUPERVISOR: 'Supervisor',
  MAINTENANCE_SUPERVISOR: 'Maintenance Supervisor',
  MAINTENANCE_ENGINEER: 'Maintenance Engineer',
  PRODUCTION_SUPERVISOR: 'Production Supervisor',
  PRODUCTION_ENGINEER: 'Production Engineer',
}

// These match the roles enforced by rpc_assign_work_order in PostgreSQL.
export const WORK_ORDER_ASSIGN_ROLES = [
  'ADMIN',
  'PLANT_MANAGER',
  'SUPERVISOR',
  'MAINTENANCE_SUPERVISOR',
  'MAINTENANCE_ENGINEER',
] as const

export const WORK_ORDER_CLOSE_ROLES = SUPERVISOR_ROLES

export function isProductionScoped(role: string | null | undefined): boolean {
  return (PRODUCTION_SCOPED_ROLES as readonly string[]).includes((role ?? '').toUpperCase())
}

export function isMaintenanceLead(role: string | null | undefined): boolean {
  return (MAINTENANCE_LEAD_ROLES as readonly string[]).includes((role ?? '').toUpperCase())
}

export function isDepartmentRequiredRole(role: string | null | undefined): boolean {
  return (DEPARTMENT_REQUIRED_ROLES as readonly string[]).includes((role ?? '').toUpperCase())
}

/** Internal stops belong to production: maintenance neither records them nor receives them. */
export function canLogInternalStops(role: string | null | undefined): boolean {
  return ['ADMIN', 'PLANT_MANAGER', ...PRODUCTION_SCOPED_ROLES].includes((role ?? '').toUpperCase())
}
