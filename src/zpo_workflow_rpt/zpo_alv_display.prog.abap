REPORT ZPO_ALV_DISPLAY.

INCLUDE ZPO_ALV_DISPLAY_TOP.
INCLUDE ZPO_ALV_DISPLAY_F01.

*======================================================================
* START-OF-SELECTION
*======================================================================
START-OF-SELECTION.
  PERFORM GET_DATA.
  PERFORM BUILD_FIELDCATALOG.
  PERFORM DISPLAY_ALV.
