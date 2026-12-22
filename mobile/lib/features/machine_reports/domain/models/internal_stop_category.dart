enum InternalStopCategory {
  internal('internal'),
  mechanical('mechanical'),
  electrical('electrical'),
  mechanicalElectrical('mechanical_electrical');

  final String code;
  const InternalStopCategory(this.code);
}
