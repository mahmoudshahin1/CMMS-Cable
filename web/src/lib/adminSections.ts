import { BellRing, Boxes, Building2, CalendarDays, ClipboardCheck, ClipboardList, FileSpreadsheet, GitBranch, History, Inbox, KeyRound, ListChecks, Mail, MessageCircle, Route, SlidersHorizontal, UsersRound, Workflow, type LucideIcon } from 'lucide-vue-next'

// Everything the admin controls, in one place. `key` is the address: /admin/<key>.
export type AdminSection = { key: string; ar: string; en: string; hintAr: string; hintEn: string; icon: LucideIcon }
export type AdminGroup = { ar: string; en: string; sections: AdminSection[] }
const s = (key: string, icon: LucideIcon, ar: string, en: string, hintAr: string, hintEn: string): AdminSection => ({ key, icon, ar, en, hintAr, hintEn })

export const ADMIN_GROUPS: AdminGroup[] = [
  { ar: 'الناس', en: 'People', sections: [
    s('users', UsersRound, 'المستخدمين والأدوار', 'Users and roles', 'ضيف أو وقف حد، غيّر كلمة السر أو الدور، واعمل أدوار جديدة', 'Add, switch off, reset passwords, and create roles'),
    s('permissions', KeyRound, 'الصلاحيات', 'Permissions', 'مين يقدر يعمل إيه، ومين يشوف أنهي صفحة', 'Who may do what and see which page'),
    s('teams', Building2, 'فرق الأقسام والورش', 'Department teams and workshops', 'مهندس ومشرفين وورشة كل قسم، وماكينات كل مشرف', 'Engineer, supervisors and workshop of each department'),
  ] },
  { ar: 'المصنع', en: 'Plant', sections: [
    s('factory', SlidersHorizontal, 'الماكينات والأقسام', 'Machines and departments', 'ضيف وعدّل الماكينات والأقسام والمصانع', 'Add and edit machines, departments and factories'),
    s('pm', ClipboardCheck, 'الصيانة الوقائية', 'Preventive maintenance', 'جداول الفحص ومواعيدها', 'Inspection plans and when they are due'),
    s('parts', Boxes, 'قطع الغيار', 'Spare parts', 'المخزون والأسعار، ومن ملف إكسيل', 'Stock and prices, also from Excel'),
  ] },
  { ar: 'البلاغات', en: 'Breakdowns', sections: [
    s('orders', ClipboardList, 'تصحيح ومسح البلاغات', 'Correct or delete orders', 'عدّل أي بلاغ أو توقف متسجل غلط', 'Fix any order or stop recorded wrongly'),
    s('order-flow', Route, 'مسار البلاغ', 'Path of a report', 'أسماء الخطوات، الموافقات، والمهلة لكل أولوية', 'Step names, approvals and time limits'),
    s('lists', ListChecks, 'القوايم الجاهزة', 'Ready-made lists', 'الأعطال الشائعة، أكواد الأعطال، أسباب التوقف', 'Common faults, failure codes, stop reasons'),
  ] },
  { ar: 'الطلبات والحضور', en: 'Requests and attendance', sections: [
    s('flows', Workflow, 'أنواع الطلبات ومساراتها', 'Requests and their paths', 'طلب إصلاح/تصنيع، فورك ليفت، أو أي طلب جديد بخطواته', 'Workshop jobs, forklifts, or any new request with its steps'),
    s('attendance', CalendarDays, 'الحضور والموظفين', 'Attendance and workers', 'الموظفين وأكوادهم، بداية الشهر، وأنواع الإجازات', 'Workers, the start of the month and kinds of leave'),
  ] },
  { ar: 'التقارير والتنبيهات', en: 'Reports and alerts', sections: [
    s('mail', Mail, 'الإيميل اليومي', 'Daily e-mail', 'تقرير الساعة 9 لكل مهندس، وسيرفر الإيميل', 'The 9 o’clock report and the mail server'),
    s('push', BellRing, 'إشعارات الموبايل', 'Phone notifications', 'إشعار يوصل للموبايل والتطبيق مقفول', 'Notifications that arrive while the app is closed'),
    s('whatsapp', MessageCircle, 'الواتساب', 'WhatsApp', 'رسالة واتساب ليك مع كل طلب جديد من الناس', 'A WhatsApp message to you for every new request'),
    s('reports', FileSpreadsheet, 'تقرير الأعطال', 'Breakdown report', 'أعطال وتوقفات أي فترة، ونزّلها إكسيل', 'Figures of any period, ready for Excel'),
  ] },
  { ar: 'النظام', en: 'System', sections: [
    s('settings', GitBranch, 'إعدادات عامة', 'General settings', 'الورديات، الخروج التلقائي، قفل الحسابات، وإيميل الأدمن', 'Shifts, automatic sign-out and contact'),
    s('inbox', Inbox, 'رسايل المستخدمين', 'User messages', 'اقرا ورد على الشكاوى والرسايل', 'Read and answer messages and complaints'),
    s('log', History, 'سجل التغييرات', 'Change log', 'كل حاجة الأدمن غيّرها، ومين غيّرها', 'Every change an admin made, and who made it'),
  ] },
]
export const ADMIN_SECTIONS = ADMIN_GROUPS.flatMap((g) => g.sections)
