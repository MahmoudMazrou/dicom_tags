/// One entry of the built-in data dictionary.
class DicomDictionaryEntry {
  /// Creates an entry.
  const DicomDictionaryEntry(this.keyword, this.vr);

  /// DICOM keyword, for example `PatientName`.
  final String keyword;

  /// Value representation, for example `PN`.
  final String vr;
}

/// A small built-in dictionary (about 100 common tags, see PS3.6).
///
/// Used to find the VR of implicit-VR data and the keyword of a tag.
abstract final class DicomDictionary {
  DicomDictionary._();

  /// Returns the entry for [tag], or `null` when it is not in the dictionary.
  static DicomDictionaryEntry? lookup(int tag) => _entries[tag];

  /// Returns the keyword of [tag], or `null` when unknown.
  static String? keywordOf(int tag) => _entries[tag]?.keyword;

  /// Returns the tag number for [keyword], or `null` when unknown.
  static int? tagOf(String keyword) => _byKeyword[keyword];

  static final Map<String, int> _byKeyword = {
    for (final e in _entries.entries) e.value.keyword: e.key,
  };

  static const Map<int, DicomDictionaryEntry> _entries = {
    0x00020000: DicomDictionaryEntry('FileMetaInformationGroupLength', 'UL'),
    0x00020001: DicomDictionaryEntry('FileMetaInformationVersion', 'OB'),
    0x00020002: DicomDictionaryEntry('MediaStorageSOPClassUID', 'UI'),
    0x00020003: DicomDictionaryEntry('MediaStorageSOPInstanceUID', 'UI'),
    0x00020010: DicomDictionaryEntry('TransferSyntaxUID', 'UI'),
    0x00020012: DicomDictionaryEntry('ImplementationClassUID', 'UI'),
    0x00020013: DicomDictionaryEntry('ImplementationVersionName', 'SH'),
    0x00080005: DicomDictionaryEntry('SpecificCharacterSet', 'CS'),
    0x00080008: DicomDictionaryEntry('ImageType', 'CS'),
    0x00080012: DicomDictionaryEntry('InstanceCreationDate', 'DA'),
    0x00080013: DicomDictionaryEntry('InstanceCreationTime', 'TM'),
    0x00080016: DicomDictionaryEntry('SOPClassUID', 'UI'),
    0x00080018: DicomDictionaryEntry('SOPInstanceUID', 'UI'),
    0x00080020: DicomDictionaryEntry('StudyDate', 'DA'),
    0x00080021: DicomDictionaryEntry('SeriesDate', 'DA'),
    0x00080022: DicomDictionaryEntry('AcquisitionDate', 'DA'),
    0x00080023: DicomDictionaryEntry('ContentDate', 'DA'),
    0x00080030: DicomDictionaryEntry('StudyTime', 'TM'),
    0x00080031: DicomDictionaryEntry('SeriesTime', 'TM'),
    0x00080032: DicomDictionaryEntry('AcquisitionTime', 'TM'),
    0x00080033: DicomDictionaryEntry('ContentTime', 'TM'),
    0x00080050: DicomDictionaryEntry('AccessionNumber', 'SH'),
    0x00080060: DicomDictionaryEntry('Modality', 'CS'),
    0x00080064: DicomDictionaryEntry('ConversionType', 'CS'),
    0x00080070: DicomDictionaryEntry('Manufacturer', 'LO'),
    0x00080080: DicomDictionaryEntry('InstitutionName', 'LO'),
    0x00080090: DicomDictionaryEntry('ReferringPhysicianName', 'PN'),
    0x00080100: DicomDictionaryEntry('CodeValue', 'SH'),
    0x00080102: DicomDictionaryEntry('CodingSchemeDesignator', 'SH'),
    0x00080104: DicomDictionaryEntry('CodeMeaning', 'LO'),
    0x00080201: DicomDictionaryEntry('TimezoneOffsetFromUTC', 'SH'),
    0x00081010: DicomDictionaryEntry('StationName', 'SH'),
    0x00081030: DicomDictionaryEntry('StudyDescription', 'LO'),
    0x00081032: DicomDictionaryEntry('ProcedureCodeSequence', 'SQ'),
    0x0008103E: DicomDictionaryEntry('SeriesDescription', 'LO'),
    0x00081050: DicomDictionaryEntry('PerformingPhysicianName', 'PN'),
    0x00081090: DicomDictionaryEntry('ManufacturerModelName', 'LO'),
    0x00081110: DicomDictionaryEntry('ReferencedStudySequence', 'SQ'),
    0x00081115: DicomDictionaryEntry('ReferencedSeriesSequence', 'SQ'),
    0x00081140: DicomDictionaryEntry('ReferencedImageSequence', 'SQ'),
    0x00081150: DicomDictionaryEntry('ReferencedSOPClassUID', 'UI'),
    0x00081155: DicomDictionaryEntry('ReferencedSOPInstanceUID', 'UI'),
    0x00082111: DicomDictionaryEntry('DerivationDescription', 'ST'),
    0x00100010: DicomDictionaryEntry('PatientName', 'PN'),
    0x00100020: DicomDictionaryEntry('PatientID', 'LO'),
    0x00100030: DicomDictionaryEntry('PatientBirthDate', 'DA'),
    0x00100040: DicomDictionaryEntry('PatientSex', 'CS'),
    0x00101010: DicomDictionaryEntry('PatientAge', 'AS'),
    0x00101020: DicomDictionaryEntry('PatientSize', 'DS'),
    0x00101030: DicomDictionaryEntry('PatientWeight', 'DS'),
    0x00180010: DicomDictionaryEntry('ContrastBolusAgent', 'LO'),
    0x00180015: DicomDictionaryEntry('BodyPartExamined', 'CS'),
    0x00180050: DicomDictionaryEntry('SliceThickness', 'DS'),
    0x00180060: DicomDictionaryEntry('KVP', 'DS'),
    0x00180088: DicomDictionaryEntry('SpacingBetweenSlices', 'DS'),
    0x00181000: DicomDictionaryEntry('DeviceSerialNumber', 'LO'),
    0x00181020: DicomDictionaryEntry('SoftwareVersions', 'LO'),
    0x00181030: DicomDictionaryEntry('ProtocolName', 'LO'),
    0x00181150: DicomDictionaryEntry('ExposureTime', 'IS'),
    0x00181151: DicomDictionaryEntry('XRayTubeCurrent', 'IS'),
    0x00181152: DicomDictionaryEntry('Exposure', 'IS'),
    0x00181164: DicomDictionaryEntry('ImagerPixelSpacing', 'DS'),
    0x00185100: DicomDictionaryEntry('PatientPosition', 'CS'),
    0x0020000D: DicomDictionaryEntry('StudyInstanceUID', 'UI'),
    0x0020000E: DicomDictionaryEntry('SeriesInstanceUID', 'UI'),
    0x00200010: DicomDictionaryEntry('StudyID', 'SH'),
    0x00200011: DicomDictionaryEntry('SeriesNumber', 'IS'),
    0x00200012: DicomDictionaryEntry('AcquisitionNumber', 'IS'),
    0x00200013: DicomDictionaryEntry('InstanceNumber', 'IS'),
    0x00200032: DicomDictionaryEntry('ImagePositionPatient', 'DS'),
    0x00200037: DicomDictionaryEntry('ImageOrientationPatient', 'DS'),
    0x00200052: DicomDictionaryEntry('FrameOfReferenceUID', 'UI'),
    0x00201041: DicomDictionaryEntry('SliceLocation', 'DS'),
    0x00204000: DicomDictionaryEntry('ImageComments', 'LT'),
    0x00280002: DicomDictionaryEntry('SamplesPerPixel', 'US'),
    0x00280004: DicomDictionaryEntry('PhotometricInterpretation', 'CS'),
    0x00280006: DicomDictionaryEntry('PlanarConfiguration', 'US'),
    0x00280008: DicomDictionaryEntry('NumberOfFrames', 'IS'),
    0x00280010: DicomDictionaryEntry('Rows', 'US'),
    0x00280011: DicomDictionaryEntry('Columns', 'US'),
    0x00280030: DicomDictionaryEntry('PixelSpacing', 'DS'),
    0x00280034: DicomDictionaryEntry('PixelAspectRatio', 'IS'),
    0x00280100: DicomDictionaryEntry('BitsAllocated', 'US'),
    0x00280101: DicomDictionaryEntry('BitsStored', 'US'),
    0x00280102: DicomDictionaryEntry('HighBit', 'US'),
    0x00280103: DicomDictionaryEntry('PixelRepresentation', 'US'),
    0x00280120: DicomDictionaryEntry('PixelPaddingValue', 'US'),
    0x00280301: DicomDictionaryEntry('BurnedInAnnotation', 'CS'),
    0x00281050: DicomDictionaryEntry('WindowCenter', 'DS'),
    0x00281051: DicomDictionaryEntry('WindowWidth', 'DS'),
    0x00281052: DicomDictionaryEntry('RescaleIntercept', 'DS'),
    0x00281053: DicomDictionaryEntry('RescaleSlope', 'DS'),
    0x00281054: DicomDictionaryEntry('RescaleType', 'LO'),
    0x00281055: DicomDictionaryEntry('WindowCenterWidthExplanation', 'LO'),
    0x00281056: DicomDictionaryEntry('VOILUTFunction', 'CS'),
    0x00281101: DicomDictionaryEntry(
      'RedPaletteColorLookupTableDescriptor',
      'US',
    ),
    0x00281102: DicomDictionaryEntry(
      'GreenPaletteColorLookupTableDescriptor',
      'US',
    ),
    0x00281103: DicomDictionaryEntry(
      'BluePaletteColorLookupTableDescriptor',
      'US',
    ),
    0x00281201: DicomDictionaryEntry('RedPaletteColorLookupTableData', 'OW'),
    0x00281202: DicomDictionaryEntry('GreenPaletteColorLookupTableData', 'OW'),
    0x00281203: DicomDictionaryEntry('BluePaletteColorLookupTableData', 'OW'),
    0x00282110: DicomDictionaryEntry('LossyImageCompression', 'CS'),
    0x00282112: DicomDictionaryEntry('LossyImageCompressionRatio', 'DS'),
    0x00289132: DicomDictionaryEntry('FrameVOILUTSequence', 'SQ'),
    0x00289145: DicomDictionaryEntry('PixelValueTransformationSequence', 'SQ'),
    0x00400254: DicomDictionaryEntry('PerformedProcedureStepDescription', 'LO'),
    0x0040A730: DicomDictionaryEntry('ContentSequence', 'SQ'),
    0x00880200: DicomDictionaryEntry('IconImageSequence', 'SQ'),
    0x52009229: DicomDictionaryEntry('SharedFunctionalGroupsSequence', 'SQ'),
    0x52009230: DicomDictionaryEntry('PerFrameFunctionalGroupsSequence', 'SQ'),
    0x7FE00001: DicomDictionaryEntry('ExtendedOffsetTable', 'OV'),
    0x7FE00002: DicomDictionaryEntry('ExtendedOffsetTableLengths', 'OV'),
    0x7FE00010: DicomDictionaryEntry('PixelData', 'OW'),
  };
}
