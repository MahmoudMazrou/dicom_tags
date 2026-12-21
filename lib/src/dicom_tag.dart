/// Numeric constants for common DICOM tags, as `(group << 16) | element`.
///
/// Generated from the public DICOM data dictionary (PS3.6). Use them with
/// `DicomTags.[]` and `DicomTags.value`.
abstract final class DicomTag {
  DicomTag._();

  /// (0002,0000) FileMetaInformationGroupLength, VR UL.
  static const int fileMetaInformationGroupLength = 0x00020000;

  /// (0002,0001) FileMetaInformationVersion, VR OB.
  static const int fileMetaInformationVersion = 0x00020001;

  /// (0002,0002) MediaStorageSOPClassUID, VR UI.
  static const int mediaStorageSopClassUid = 0x00020002;

  /// (0002,0003) MediaStorageSOPInstanceUID, VR UI.
  static const int mediaStorageSopInstanceUid = 0x00020003;

  /// (0002,0010) TransferSyntaxUID, VR UI.
  static const int transferSyntaxUid = 0x00020010;

  /// (0002,0012) ImplementationClassUID, VR UI.
  static const int implementationClassUid = 0x00020012;

  /// (0002,0013) ImplementationVersionName, VR SH.
  static const int implementationVersionName = 0x00020013;

  /// (0008,0005) SpecificCharacterSet, VR CS.
  static const int specificCharacterSet = 0x00080005;

  /// (0008,0008) ImageType, VR CS.
  static const int imageType = 0x00080008;

  /// (0008,0012) InstanceCreationDate, VR DA.
  static const int instanceCreationDate = 0x00080012;

  /// (0008,0013) InstanceCreationTime, VR TM.
  static const int instanceCreationTime = 0x00080013;

  /// (0008,0016) SOPClassUID, VR UI.
  static const int sopClassUid = 0x00080016;

  /// (0008,0018) SOPInstanceUID, VR UI.
  static const int sopInstanceUid = 0x00080018;

  /// (0008,0020) StudyDate, VR DA.
  static const int studyDate = 0x00080020;

  /// (0008,0021) SeriesDate, VR DA.
  static const int seriesDate = 0x00080021;

  /// (0008,0022) AcquisitionDate, VR DA.
  static const int acquisitionDate = 0x00080022;

  /// (0008,0023) ContentDate, VR DA.
  static const int contentDate = 0x00080023;

  /// (0008,0030) StudyTime, VR TM.
  static const int studyTime = 0x00080030;

  /// (0008,0031) SeriesTime, VR TM.
  static const int seriesTime = 0x00080031;

  /// (0008,0032) AcquisitionTime, VR TM.
  static const int acquisitionTime = 0x00080032;

  /// (0008,0033) ContentTime, VR TM.
  static const int contentTime = 0x00080033;

  /// (0008,0050) AccessionNumber, VR SH.
  static const int accessionNumber = 0x00080050;

  /// (0008,0060) Modality, VR CS.
  static const int modality = 0x00080060;

  /// (0008,0064) ConversionType, VR CS.
  static const int conversionType = 0x00080064;

  /// (0008,0070) Manufacturer, VR LO.
  static const int manufacturer = 0x00080070;

  /// (0008,0080) InstitutionName, VR LO.
  static const int institutionName = 0x00080080;

  /// (0008,0090) ReferringPhysicianName, VR PN.
  static const int referringPhysicianName = 0x00080090;

  /// (0008,0100) CodeValue, VR SH.
  static const int codeValue = 0x00080100;

  /// (0008,0102) CodingSchemeDesignator, VR SH.
  static const int codingSchemeDesignator = 0x00080102;

  /// (0008,0104) CodeMeaning, VR LO.
  static const int codeMeaning = 0x00080104;

  /// (0008,0201) TimezoneOffsetFromUTC, VR SH.
  static const int timezoneOffsetFromUtc = 0x00080201;

  /// (0008,1010) StationName, VR SH.
  static const int stationName = 0x00081010;

  /// (0008,1030) StudyDescription, VR LO.
  static const int studyDescription = 0x00081030;

  /// (0008,1032) ProcedureCodeSequence, VR SQ.
  static const int procedureCodeSequence = 0x00081032;

  /// (0008,103E) SeriesDescription, VR LO.
  static const int seriesDescription = 0x0008103E;

  /// (0008,1050) PerformingPhysicianName, VR PN.
  static const int performingPhysicianName = 0x00081050;

  /// (0008,1090) ManufacturerModelName, VR LO.
  static const int manufacturerModelName = 0x00081090;

  /// (0008,1110) ReferencedStudySequence, VR SQ.
  static const int referencedStudySequence = 0x00081110;

  /// (0008,1115) ReferencedSeriesSequence, VR SQ.
  static const int referencedSeriesSequence = 0x00081115;

  /// (0008,1140) ReferencedImageSequence, VR SQ.
  static const int referencedImageSequence = 0x00081140;

  /// (0008,1150) ReferencedSOPClassUID, VR UI.
  static const int referencedSopClassUid = 0x00081150;

  /// (0008,1155) ReferencedSOPInstanceUID, VR UI.
  static const int referencedSopInstanceUid = 0x00081155;

  /// (0008,2111) DerivationDescription, VR ST.
  static const int derivationDescription = 0x00082111;

  /// (0010,0010) PatientName, VR PN.
  static const int patientName = 0x00100010;

  /// (0010,0020) PatientID, VR LO.
  static const int patientId = 0x00100020;

  /// (0010,0030) PatientBirthDate, VR DA.
  static const int patientBirthDate = 0x00100030;

  /// (0010,0040) PatientSex, VR CS.
  static const int patientSex = 0x00100040;

  /// (0010,1010) PatientAge, VR AS.
  static const int patientAge = 0x00101010;

  /// (0010,1020) PatientSize, VR DS.
  static const int patientSize = 0x00101020;

  /// (0010,1030) PatientWeight, VR DS.
  static const int patientWeight = 0x00101030;

  /// (0018,0010) ContrastBolusAgent, VR LO.
  static const int contrastBolusAgent = 0x00180010;

  /// (0018,0015) BodyPartExamined, VR CS.
  static const int bodyPartExamined = 0x00180015;

  /// (0018,0050) SliceThickness, VR DS.
  static const int sliceThickness = 0x00180050;

  /// (0018,0060) KVP, VR DS.
  static const int kvp = 0x00180060;

  /// (0018,0088) SpacingBetweenSlices, VR DS.
  static const int spacingBetweenSlices = 0x00180088;

  /// (0018,1000) DeviceSerialNumber, VR LO.
  static const int deviceSerialNumber = 0x00181000;

  /// (0018,1020) SoftwareVersions, VR LO.
  static const int softwareVersions = 0x00181020;

  /// (0018,1030) ProtocolName, VR LO.
  static const int protocolName = 0x00181030;

  /// (0018,1150) ExposureTime, VR IS.
  static const int exposureTime = 0x00181150;

  /// (0018,1151) XRayTubeCurrent, VR IS.
  static const int xRayTubeCurrent = 0x00181151;

  /// (0018,1152) Exposure, VR IS.
  static const int exposure = 0x00181152;

  /// (0018,1164) ImagerPixelSpacing, VR DS.
  static const int imagerPixelSpacing = 0x00181164;

  /// (0018,5100) PatientPosition, VR CS.
  static const int patientPosition = 0x00185100;

  /// (0020,000D) StudyInstanceUID, VR UI.
  static const int studyInstanceUid = 0x0020000D;

  /// (0020,000E) SeriesInstanceUID, VR UI.
  static const int seriesInstanceUid = 0x0020000E;

  /// (0020,0010) StudyID, VR SH.
  static const int studyId = 0x00200010;

  /// (0020,0011) SeriesNumber, VR IS.
  static const int seriesNumber = 0x00200011;

  /// (0020,0012) AcquisitionNumber, VR IS.
  static const int acquisitionNumber = 0x00200012;

  /// (0020,0013) InstanceNumber, VR IS.
  static const int instanceNumber = 0x00200013;

  /// (0020,0032) ImagePositionPatient, VR DS.
  static const int imagePositionPatient = 0x00200032;

  /// (0020,0037) ImageOrientationPatient, VR DS.
  static const int imageOrientationPatient = 0x00200037;

  /// (0020,0052) FrameOfReferenceUID, VR UI.
  static const int frameOfReferenceUid = 0x00200052;

  /// (0020,1041) SliceLocation, VR DS.
  static const int sliceLocation = 0x00201041;

  /// (0020,4000) ImageComments, VR LT.
  static const int imageComments = 0x00204000;

  /// (0028,0002) SamplesPerPixel, VR US.
  static const int samplesPerPixel = 0x00280002;

  /// (0028,0004) PhotometricInterpretation, VR CS.
  static const int photometricInterpretation = 0x00280004;

  /// (0028,0006) PlanarConfiguration, VR US.
  static const int planarConfiguration = 0x00280006;

  /// (0028,0008) NumberOfFrames, VR IS.
  static const int numberOfFrames = 0x00280008;

  /// (0028,0010) Rows, VR US.
  static const int rows = 0x00280010;

  /// (0028,0011) Columns, VR US.
  static const int columns = 0x00280011;

  /// (0028,0030) PixelSpacing, VR DS.
  static const int pixelSpacing = 0x00280030;

  /// (0028,0034) PixelAspectRatio, VR IS.
  static const int pixelAspectRatio = 0x00280034;

  /// (0028,0100) BitsAllocated, VR US.
  static const int bitsAllocated = 0x00280100;

  /// (0028,0101) BitsStored, VR US.
  static const int bitsStored = 0x00280101;

  /// (0028,0102) HighBit, VR US.
  static const int highBit = 0x00280102;

  /// (0028,0103) PixelRepresentation, VR US.
  static const int pixelRepresentation = 0x00280103;

  /// (0028,0120) PixelPaddingValue, VR US or SS.
  static const int pixelPaddingValue = 0x00280120;

  /// (0028,9132) FrameVOILUTSequence, VR SQ.
  static const int frameVoiLutSequence = 0x00289132;

  /// (0028,9145) PixelValueTransformationSequence, VR SQ.
  static const int pixelValueTransformationSequence = 0x00289145;

  /// (0028,0301) BurnedInAnnotation, VR CS.
  static const int burnedInAnnotation = 0x00280301;

  /// (0028,1050) WindowCenter, VR DS.
  static const int windowCenter = 0x00281050;

  /// (0028,1051) WindowWidth, VR DS.
  static const int windowWidth = 0x00281051;

  /// (0028,1052) RescaleIntercept, VR DS.
  static const int rescaleIntercept = 0x00281052;

  /// (0028,1053) RescaleSlope, VR DS.
  static const int rescaleSlope = 0x00281053;

  /// (0028,1054) RescaleType, VR LO.
  static const int rescaleType = 0x00281054;

  /// (0028,1055) WindowCenterWidthExplanation, VR LO.
  static const int windowCenterWidthExplanation = 0x00281055;

  /// (0028,1056) VOILUTFunction, VR CS.
  static const int voiLutFunction = 0x00281056;

  /// (0028,1101) RedPaletteColorLookupTableDescriptor, VR US or SS.
  static const int redPaletteColorLookupTableDescriptor = 0x00281101;

  /// (0028,1102) GreenPaletteColorLookupTableDescriptor, VR US or SS.
  static const int greenPaletteColorLookupTableDescriptor = 0x00281102;

  /// (0028,1103) BluePaletteColorLookupTableDescriptor, VR US or SS.
  static const int bluePaletteColorLookupTableDescriptor = 0x00281103;

  /// (0028,1201) RedPaletteColorLookupTableData, VR OW.
  static const int redPaletteColorLookupTableData = 0x00281201;

  /// (0028,1202) GreenPaletteColorLookupTableData, VR OW.
  static const int greenPaletteColorLookupTableData = 0x00281202;

  /// (0028,1203) BluePaletteColorLookupTableData, VR OW.
  static const int bluePaletteColorLookupTableData = 0x00281203;

  /// (0028,2110) LossyImageCompression, VR CS.
  static const int lossyImageCompression = 0x00282110;

  /// (0028,2112) LossyImageCompressionRatio, VR DS.
  static const int lossyImageCompressionRatio = 0x00282112;

  /// (0040,0254) PerformedProcedureStepDescription, VR LO.
  static const int performedProcedureStepDescription = 0x00400254;

  /// (0040,A730) ContentSequence, VR SQ.
  static const int contentSequence = 0x0040A730;

  /// (0088,0200) IconImageSequence, VR SQ.
  static const int iconImageSequence = 0x00880200;

  /// (5200,9229) SharedFunctionalGroupsSequence, VR SQ.
  static const int sharedFunctionalGroupsSequence = 0x52009229;

  /// (5200,9230) PerFrameFunctionalGroupsSequence, VR SQ.
  static const int perFrameFunctionalGroupsSequence = 0x52009230;

  /// (7FE0,0001) ExtendedOffsetTable, VR OV.
  static const int extendedOffsetTable = 0x7FE00001;

  /// (7FE0,0002) ExtendedOffsetTableLengths, VR OV.
  static const int extendedOffsetTableLengths = 0x7FE00002;

  /// (7FE0,0010) PixelData, VR OW.
  static const int pixelData = 0x7FE00010;
}
