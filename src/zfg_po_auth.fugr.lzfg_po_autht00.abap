*---------------------------------------------------------------------*
*    view related data declarations
*---------------------------------------------------------------------*
*...processing: ZPO_USER_MAP....................................*
DATA:  BEGIN OF STATUS_ZPO_USER_MAP                  .   "state vector
         INCLUDE STRUCTURE VIMSTATUS.
DATA:  END OF STATUS_ZPO_USER_MAP                  .
CONTROLS: TCTRL_ZPO_USER_MAP
            TYPE TABLEVIEW USING SCREEN '0001'.
*.........table declarations:.................................*
TABLES: *ZPO_USER_MAP                  .
TABLES: ZPO_USER_MAP                   .

* general table data declarations..............
  INCLUDE LSVIMTDT                                .
