class ZCL_Z_TASK_API_DPC_EXT definition
  public
  inheriting from ZCL_Z_TASK_API_DPC
  create public .

public section.

  methods /IWBEP/IF_MGW_APPL_SRV_RUNTIME~CREATE_DEEP_ENTITY
    redefinition .
  methods /IWBEP/IF_MGW_APPL_SRV_RUNTIME~EXECUTE_ACTION
    redefinition .
protected section.

  methods TASKITEMSET_CREATE_ENTITY
    redefinition .
  methods TASKITEMSET_GET_ENTITYSET
    redefinition .
  methods TASKITEMSET_UPDATE_ENTITY
    redefinition .
  methods TASKSET_CREATE_ENTITY
    redefinition .
  methods TASKSET_GET_ENTITY
    redefinition .
  methods TASKSET_GET_ENTITYSET
    redefinition .
  methods TASKSET_UPDATE_ENTITY
    redefinition .
private section.
ENDCLASS.



CLASS ZCL_Z_TASK_API_DPC_EXT IMPLEMENTATION.


METHOD /iwbep/if_mgw_appl_srv_runtime~create_deep_entity.

  TYPES:
    BEGIN OF lty_wi_chk,
      wi_id   TYPE sww_wiid,
      wi_stat TYPE swwwihead-wi_stat,
      done_on TYPE sww_aed,
    END OF lty_wi_chk,
    lty_t_wi_chk TYPE STANDARD TABLE OF lty_wi_chk WITH DEFAULT KEY,

    BEGIN OF lty_release_chk,
      frggr TYPE frggr,
      frgrl TYPE frgrl,
    END OF lty_release_chk.

* Constants for pricing condition
* PB00 = Gross Price (manual entry takes priority over info record)
  CONSTANTS:
    lc_cond_type_price TYPE bapimepocond-cond_type   VALUE 'PB00',
    lc_change_id_new   TYPE bapimepocond-change_id   VALUE 'I',
    lc_change_id_upd   TYPE bapimepocond-change_id   VALUE 'U'.

  DATA:
    ls_deep             TYPE zstr_task,
    lt_item             TYPE ztt_taskitem_d,
    ls_response         TYPE zcl_z_task_api_mpc=>ts_task,
    lv_input_po         TYPE ebeln,
    lv_existing_po      TYPE ebeln,
    lv_result_po        TYPE ebeln,
    lv_po_item          TYPE ebelp,
    lv_item_count       TYPE i VALUE 0,
    lv_max_po_item      TYPE ebelp,
    lv_next_item_i      TYPE i VALUE 0,
    lv_has_po_change    TYPE abap_bool VALUE abap_false,
    lv_has_email_change TYPE abap_bool VALUE abap_false,
    lv_item_changed     TYPE abap_bool VALUE abap_false,
    lv_schedule_changed TYPE abap_bool VALUE abap_false,
    lv_cond_count       TYPE i,
    lv_vendor           TYPE lifnr,
    lv_material         TYPE matnr,
    lv_err_text         TYPE bapi_msg,
    lv_msg_type         TYPE symsgty,
    lv_requester_email  TYPE ad_smtpadr,
    lv_current_status   TYPE string,
    lv_decision         TYPE string,
    lv_decision_norm    TYPE string,
    lt_active_wi        TYPE lty_t_wi_chk,
    lt_hist_wi          TYPE lty_t_wi_chk,
    lt_container        TYPE STANDARD TABLE OF swr_cont WITH DEFAULT KEY,
    ls_release_chk      TYPE lty_release_chk.

  DATA:
    ls_header      TYPE bapimepoheader,
    ls_headerx     TYPE bapimepoheaderx,
    lt_bapi_item   TYPE STANDARD TABLE OF bapimepoitem  WITH DEFAULT KEY,
    ls_bapi_item   TYPE bapimepoitem,
    lt_bapi_itemx  TYPE STANDARD TABLE OF bapimepoitemx WITH DEFAULT KEY,
    ls_bapi_itemx  TYPE bapimepoitemx,
    lt_poschedule  TYPE STANDARD TABLE OF bapimeposchedule WITH DEFAULT KEY,
    ls_poschedule  TYPE bapimeposchedule,
    lt_poschedulex TYPE STANDARD TABLE OF bapimeposchedulx WITH DEFAULT KEY,
    ls_poschedulex TYPE bapimeposchedulx,
    lt_pocond      TYPE STANDARD TABLE OF bapimepocond  WITH DEFAULT KEY,
    ls_pocond      TYPE bapimepocond,
    lt_pocondx     TYPE STANDARD TABLE OF bapimepocondx WITH DEFAULT KEY,
    ls_pocondx     TYPE bapimepocondx,
    lt_return      TYPE STANDARD TABLE OF bapiret2 WITH DEFAULT KEY.

  DATA:
    ls_email_map TYPE zpo_email_map.

  DATA:
    lo_msg  TYPE REF TO /iwbep/if_message_container,
    lx_root TYPE REF TO cx_root,
    lx_busi TYPE REF TO /iwbep/cx_mgw_busi_exception.

  FIELD-SYMBOLS:
    <lfs_item>      TYPE zstr_taskitem,
    <lfs_return>    TYPE bapiret2,
    <lfs_hist_wi>   TYPE lty_wi_chk,
    <lfs_container> TYPE swr_cont.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

  TRY.

      IF iv_entity_set_name <> 'TaskSet'.
        lo_msg->add_message_text_only(
          iv_msg_type = 'E'
          iv_msg_text = 'Deep insert is only implemented for TaskSet'(006)
        ).

        RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
          EXPORTING
            message_container = lo_msg.
      ENDIF.

      CLEAR ls_deep.
      io_data_provider->read_entry_data(
        IMPORTING
          es_data = ls_deep
      ).

      lt_item = ls_deep-taskitemset.

      IF ls_deep-po_number IS NOT INITIAL.
        lv_input_po = ls_deep-po_number.

        CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
          EXPORTING
            input  = lv_input_po
          IMPORTING
            output = lv_input_po.

        SELECT SINGLE ebeln
          FROM ekko
          WHERE ebeln = @lv_input_po
          INTO @lv_existing_po.
      ENDIF.

      IF ls_deep-requester_email IS NOT INITIAL.
        lv_requester_email = ls_deep-requester_email.
        TRANSLATE lv_requester_email TO LOWER CASE.
      ENDIF.

      CLEAR:
        ls_header,
        ls_headerx,
        lt_bapi_item,
        lt_bapi_itemx,
        lt_poschedule,
        lt_poschedulex,
        lt_pocond,
        lt_pocondx,
        lt_return,
        ls_email_map.

*---------------------------------------------------------------------*
* CREATE
*---------------------------------------------------------------------*
      IF ls_deep-po_number IS INITIAL.

        IF ls_deep-comp_code IS INITIAL OR
           ls_deep-doc_type  IS INITIAL OR
           ls_deep-vendor    IS INITIAL OR
           ls_deep-purch_org IS INITIAL OR
           ls_deep-pur_group IS INITIAL OR
           ls_deep-currency  IS INITIAL.

          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = 'Missing mandatory PO header fields for create'(007)
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.

        IF lt_item IS INITIAL.
          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = 'At least one TaskItemSet row is required for create'(008)
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.

        lv_vendor = ls_deep-vendor.
        CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
          EXPORTING
            input  = lv_vendor
          IMPORTING
            output = lv_vendor.

        ls_header-comp_code = ls_deep-comp_code.
        ls_header-doc_type  = ls_deep-doc_type.
        ls_header-vendor    = lv_vendor.
        ls_header-purch_org = ls_deep-purch_org.
        ls_header-pur_group = ls_deep-pur_group.
        ls_header-currency  = ls_deep-currency.

        ls_headerx-comp_code = 'X'.
        ls_headerx-doc_type  = 'X'.
        ls_headerx-vendor    = 'X'.
        ls_headerx-purch_org = 'X'.
        ls_headerx-pur_group = 'X'.
        ls_headerx-currency  = 'X'.

        LOOP AT lt_item ASSIGNING <lfs_item>.

          IF <lfs_item>-material  IS INITIAL OR
             <lfs_item>-plant     IS INITIAL OR
             <lfs_item>-quantity  IS INITIAL OR
             <lfs_item>-net_price IS INITIAL.

            lo_msg->add_message_text_only(
              iv_msg_type = 'E'
              iv_msg_text = 'Each item requires Material, Plant, Quantity and NetPrice'(009)
            ).

            RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
              EXPORTING
                message_container = lo_msg.
          ENDIF.

          CLEAR:
            ls_bapi_item,
            ls_bapi_itemx,
            ls_poschedule,
            ls_poschedulex,
            ls_pocond,
            ls_pocondx.

          IF <lfs_item>-po_item IS INITIAL.
            lv_item_count = lv_item_count + 10.
            lv_po_item    = lv_item_count.
          ELSE.
            lv_po_item = <lfs_item>-po_item.
          ENDIF.

          CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
            EXPORTING
              input  = lv_po_item
            IMPORTING
              output = lv_po_item.

          lv_material = <lfs_item>-material.
          CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
            EXPORTING
              input  = lv_material
            IMPORTING
              output = lv_material.

          ls_bapi_item-po_item   = lv_po_item.
          ls_bapi_item-material  = lv_material.
          ls_bapi_item-plant     = <lfs_item>-plant.
          ls_bapi_item-quantity  = <lfs_item>-quantity.
          ls_bapi_item-net_price = <lfs_item>-net_price.

          IF <lfs_item>-po_unit IS NOT INITIAL.
            ls_bapi_item-po_unit = <lfs_item>-po_unit.
          ENDIF.

          IF <lfs_item>-short_text IS NOT INITIAL.
            ls_bapi_item-short_text = <lfs_item>-short_text.
          ENDIF.

          IF <lfs_item>-price_unit IS NOT INITIAL.
            ls_bapi_item-price_unit = <lfs_item>-price_unit.
          ENDIF.

          APPEND ls_bapi_item TO lt_bapi_item.

          ls_bapi_itemx-po_item   = lv_po_item.
          ls_bapi_itemx-po_itemx  = 'X'.
          ls_bapi_itemx-material  = 'X'.
          ls_bapi_itemx-plant     = 'X'.
          ls_bapi_itemx-quantity  = 'X'.
          ls_bapi_itemx-net_price = 'X'.

          IF <lfs_item>-po_unit IS NOT INITIAL.
            ls_bapi_itemx-po_unit = 'X'.
          ENDIF.

          IF <lfs_item>-short_text IS NOT INITIAL.
            ls_bapi_itemx-short_text = 'X'.
          ENDIF.

          IF <lfs_item>-price_unit IS NOT INITIAL.
            ls_bapi_itemx-price_unit = 'X'.
          ENDIF.

          APPEND ls_bapi_itemx TO lt_bapi_itemx.

*---------------------------------------------------------------------*
* Force NET PRICE via POCOND (manual condition PB00)
* BAPIMEPOITEM-NET_PRICE bị SAP override bằng info record /
* last document price. POCOND với change_id='I' (Insert)
* tạo manual condition và ưu tiên hơn auto-pricing.
*---------------------------------------------------------------------*
          IF <lfs_item>-net_price IS NOT INITIAL.
            lv_cond_count = lv_cond_count + 1.

            ls_pocond-itm_number  = lv_po_item.
            ls_pocond-cond_st_no  = '01'.
            ls_pocond-cond_count  = '01'.
            ls_pocond-cond_type   = lc_cond_type_price.
            ls_pocond-cond_value  = <lfs_item>-net_price.
            ls_pocond-currency    = ls_deep-currency.
            ls_pocond-change_id   = lc_change_id_new.

            IF <lfs_item>-price_unit IS NOT INITIAL.
              ls_pocond-cond_p_unt = <lfs_item>-price_unit.
            ELSE.
              ls_pocond-cond_p_unt = 1.
            ENDIF.

            IF <lfs_item>-po_unit IS NOT INITIAL.
              ls_pocond-cond_unit = <lfs_item>-po_unit.
            ENDIF.

            APPEND ls_pocond TO lt_pocond.

            ls_pocondx-itm_number   = lv_po_item.
            ls_pocondx-cond_st_no   = '01'.
            ls_pocondx-cond_count   = '01'.
            ls_pocondx-itm_numberx  = 'X'.
            ls_pocondx-cond_st_nox  = 'X'.
            ls_pocondx-cond_type    = 'X'.
            ls_pocondx-cond_value   = 'X'.
            ls_pocondx-currency     = 'X'.
            ls_pocondx-change_id    = 'X'.
            ls_pocondx-cond_p_unt   = 'X'.

            IF <lfs_item>-po_unit IS NOT INITIAL.
              ls_pocondx-cond_unit = 'X'.
            ENDIF.

            APPEND ls_pocondx TO lt_pocondx.
          ENDIF.

          ls_poschedule-po_item    = lv_po_item.
          ls_poschedule-sched_line = '0001'.
          ls_poschedule-quantity   = <lfs_item>-quantity.

          IF <lfs_item>-delivery_date IS NOT INITIAL.
            ls_poschedule-delivery_date = <lfs_item>-delivery_date.
          ENDIF.

          APPEND ls_poschedule TO lt_poschedule.

          ls_poschedulex-po_item     = lv_po_item.
          ls_poschedulex-sched_line  = '0001'.
          ls_poschedulex-po_itemx    = 'X'.
          ls_poschedulex-sched_linex = 'X'.
          ls_poschedulex-quantity    = 'X'.

          IF <lfs_item>-delivery_date IS NOT INITIAL.
            ls_poschedulex-delivery_date = 'X'.
          ENDIF.

          APPEND ls_poschedulex TO lt_poschedulex.

        ENDLOOP.

        CALL FUNCTION 'BAPI_PO_CREATE1'
          EXPORTING
            poheader         = ls_header
            poheaderx        = ls_headerx
          IMPORTING
            exppurchaseorder = lv_result_po
          TABLES
            poitem           = lt_bapi_item
            poitemx          = lt_bapi_itemx
            poschedule       = lt_poschedule
            poschedulex      = lt_poschedulex
            pocond           = lt_pocond
            pocondx          = lt_pocondx
            return           = lt_return.

*---------------------------------------------------------------------*
* UPDATE
*---------------------------------------------------------------------*
      ELSE.

        IF lv_existing_po IS INITIAL.
          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = 'PO does not exist. Create it first, then update.'(011)
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.

*-----------------------------------------------------------------*
* BLOCK UPDATE IF PO IS APPROVED / REJECTED (FINALIZED)
*-----------------------------------------------------------------*
        CLEAR ls_release_chk.
        SELECT SINGLE
          frggr,
          frgrl
          FROM ekko
          WHERE ebeln = @lv_existing_po
          INTO CORRESPONDING FIELDS OF @ls_release_chk.

        CLEAR:
          lt_active_wi,
          lt_hist_wi,
          lv_decision,
          lv_decision_norm,
          lv_current_status.

        SELECT
          head~wi_id      AS wi_id,
          head~wi_stat    AS wi_stat,
          head~wi_aed     AS done_on
          FROM sww_wi2obj AS obj
          INNER JOIN swwwihead AS head
            ON head~wi_id = obj~wi_id
          WHERE obj~instid       = @lv_existing_po
            AND head~wi_rh_task LIKE 'TS%'
            AND ( head~wi_stat = 'READY'
               OR head~wi_stat = 'STARTED'
               OR head~wi_stat = 'SELECTED'
               OR head~wi_stat = 'WAITING' )
          INTO TABLE @lt_active_wi.

        IF lt_active_wi IS NOT INITIAL.
          lv_current_status = 'PENDING'.
        ELSEIF ls_release_chk-frgrl = 'X'.
          lv_current_status = 'PENDING'.
        ELSE.
          SELECT
            head~wi_id      AS wi_id,
            head~wi_stat    AS wi_stat,
            head~wi_aed     AS done_on
            FROM sww_wi2obj AS obj
            INNER JOIN swwwihead AS head
              ON head~wi_id = obj~wi_id
            WHERE obj~instid       = @lv_existing_po
              AND head~wi_rh_task LIKE 'TS%'
              AND head~wi_stat     = 'COMPLETED'
            INTO TABLE @lt_hist_wi.

          IF lt_hist_wi IS NOT INITIAL.
            SORT lt_hist_wi BY wi_id DESCENDING.
            DELETE ADJACENT DUPLICATES FROM lt_hist_wi COMPARING wi_id.
            SORT lt_hist_wi BY done_on DESCENDING wi_id DESCENDING.

            LOOP AT lt_hist_wi ASSIGNING <lfs_hist_wi>.
              CLEAR:
                lt_container,
                lv_decision.

              CALL FUNCTION 'SAP_WAPI_READ_CONTAINER'
                EXPORTING
                  workitem_id      = <lfs_hist_wi>-wi_id
                TABLES
                  simple_container = lt_container
                EXCEPTIONS
                  OTHERS           = 1.

              IF sy-subrc <> 0.
                CONTINUE.
              ENDIF.

              LOOP AT lt_container ASSIGNING <lfs_container>.
                IF <lfs_container>-element CP 'DECISION*'.
                  lv_decision = <lfs_container>-value.
                  EXIT.
                ENDIF.
              ENDLOOP.

              IF lv_decision IS NOT INITIAL.
                EXIT.
              ENDIF.
            ENDLOOP.
          ENDIF.

          lv_decision_norm = lv_decision.
          TRANSLATE lv_decision_norm TO UPPER CASE.
          CONDENSE lv_decision_norm.

          IF lv_decision_norm = 'RELEASED'
             OR lv_decision_norm = 'APPROVED'
             OR lv_decision_norm = 'APPROVE'.
            lv_current_status = 'APPROVED'.
          ELSEIF lv_decision_norm = 'REJECTED'
              OR lv_decision_norm = 'REJECT'
              OR lv_decision_norm = 'NOT_RELEASED'.
            lv_current_status = 'REJECTED'.
          ELSE.
            IF ls_release_chk-frggr IS INITIAL.
              lv_current_status = 'APPROVED'.
            ELSE.
              lv_current_status = 'PENDING'.
            ENDIF.
          ENDIF.
        ENDIF.

        IF lv_current_status = 'APPROVED'
           OR lv_current_status = 'REJECTED'.
          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = |{ 'Cannot update PO. Current status:'(022) } { lv_current_status }|
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.
*-----------------------------------------------------------------*
* END BLOCK CHECK
*-----------------------------------------------------------------*

        lv_result_po = lv_existing_po.

        IF ls_deep-comp_code IS NOT INITIAL.
          ls_header-comp_code  = ls_deep-comp_code.
          ls_headerx-comp_code = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF ls_deep-doc_type IS NOT INITIAL.
          ls_header-doc_type  = ls_deep-doc_type.
          ls_headerx-doc_type = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF ls_deep-vendor IS NOT INITIAL.
          lv_vendor = ls_deep-vendor.

          CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
            EXPORTING
              input  = lv_vendor
            IMPORTING
              output = lv_vendor.

          ls_header-vendor  = lv_vendor.
          ls_headerx-vendor = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF ls_deep-purch_org IS NOT INITIAL.
          ls_header-purch_org  = ls_deep-purch_org.
          ls_headerx-purch_org = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF ls_deep-pur_group IS NOT INITIAL.
          ls_header-pur_group  = ls_deep-pur_group.
          ls_headerx-pur_group = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF ls_deep-currency IS NOT INITIAL.
          ls_header-currency  = ls_deep-currency.
          ls_headerx-currency = 'X'.
          lv_has_po_change = abap_true.
        ENDIF.

        IF lv_requester_email IS NOT INITIAL.
          lv_has_email_change = abap_true.
        ENDIF.

        SELECT MAX( ebelp )
          FROM ekpo
          WHERE ebeln = @lv_existing_po
          INTO @lv_max_po_item.

        IF lv_max_po_item IS INITIAL.
          lv_next_item_i = 0.
        ELSE.
          lv_next_item_i = lv_max_po_item.
        ENDIF.

        LOOP AT lt_item ASSIGNING <lfs_item>.

          CLEAR:
            ls_bapi_item,
            ls_bapi_itemx,
            ls_poschedule,
            ls_poschedulex,
            ls_pocond,
            ls_pocondx.

          lv_item_changed     = abap_false.
          lv_schedule_changed = abap_false.

          IF <lfs_item>-po_item IS INITIAL.

            IF <lfs_item>-material  IS INITIAL OR
               <lfs_item>-plant     IS INITIAL OR
               <lfs_item>-quantity  IS INITIAL OR
               <lfs_item>-net_price IS INITIAL.

              lo_msg->add_message_text_only(
                iv_msg_type = 'E'
                iv_msg_text = 'New item requires Material, Plant, Quantity and NetPrice'(010)
              ).

              RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
                EXPORTING
                  message_container = lo_msg.
            ENDIF.

            lv_next_item_i = lv_next_item_i + 10.
            lv_po_item     = lv_next_item_i.

          ELSE.
            lv_po_item = <lfs_item>-po_item.
          ENDIF.

          CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
            EXPORTING
              input  = lv_po_item
            IMPORTING
              output = lv_po_item.

          ls_bapi_item-po_item   = lv_po_item.
          ls_bapi_itemx-po_item  = lv_po_item.
          ls_bapi_itemx-po_itemx = 'X'.

          IF <lfs_item>-material IS NOT INITIAL.
            lv_material = <lfs_item>-material.

            CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
              EXPORTING
                input  = lv_material
              IMPORTING
                output = lv_material.

            ls_bapi_item-material  = lv_material.
            ls_bapi_itemx-material = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
          ENDIF.

          IF <lfs_item>-plant IS NOT INITIAL.
            ls_bapi_item-plant  = <lfs_item>-plant.
            ls_bapi_itemx-plant = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
          ENDIF.

          IF <lfs_item>-quantity IS NOT INITIAL.
            ls_bapi_item-quantity  = <lfs_item>-quantity.
            ls_bapi_itemx-quantity = 'X'.

            ls_poschedule-po_item    = lv_po_item.
            ls_poschedule-sched_line = '0001'.
            ls_poschedule-quantity   = <lfs_item>-quantity.

            ls_poschedulex-po_item     = lv_po_item.
            ls_poschedulex-sched_line  = '0001'.
            ls_poschedulex-po_itemx    = 'X'.
            ls_poschedulex-sched_linex = 'X'.
            ls_poschedulex-quantity    = 'X'.

            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
            lv_schedule_changed = abap_true.
          ENDIF.

          IF <lfs_item>-po_unit IS NOT INITIAL.
            ls_bapi_item-po_unit  = <lfs_item>-po_unit.
            ls_bapi_itemx-po_unit = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
          ENDIF.

          IF <lfs_item>-short_text IS NOT INITIAL.
            ls_bapi_item-short_text  = <lfs_item>-short_text.
            ls_bapi_itemx-short_text = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
          ENDIF.

          IF <lfs_item>-net_price IS NOT INITIAL.
            ls_bapi_item-net_price  = <lfs_item>-net_price.
            ls_bapi_itemx-net_price = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.

* Override price via POCOND on UPDATE too
            ls_pocond-itm_number  = lv_po_item.
            ls_pocond-cond_st_no  = '01'.
            ls_pocond-cond_count  = '01'.
            ls_pocond-cond_type   = lc_cond_type_price.
            ls_pocond-cond_value  = <lfs_item>-net_price.
            ls_pocond-change_id   = lc_change_id_upd.

            IF <lfs_item>-price_unit IS NOT INITIAL.
              ls_pocond-cond_p_unt = <lfs_item>-price_unit.
            ELSE.
              ls_pocond-cond_p_unt = 1.
            ENDIF.

            IF ls_deep-currency IS NOT INITIAL.
              ls_pocond-currency = ls_deep-currency.
            ENDIF.

            APPEND ls_pocond TO lt_pocond.

            ls_pocondx-itm_number   = lv_po_item.
            ls_pocondx-cond_st_no   = '01'.
            ls_pocondx-cond_count   = '01'.
            ls_pocondx-itm_numberx  = 'X'.
            ls_pocondx-cond_st_nox  = 'X'.
            ls_pocondx-cond_value   = 'X'.
            ls_pocondx-cond_p_unt   = 'X'.
            ls_pocondx-change_id    = 'X'.

            APPEND ls_pocondx TO lt_pocondx.
          ENDIF.

          IF <lfs_item>-price_unit IS NOT INITIAL.
            ls_bapi_item-price_unit  = <lfs_item>-price_unit.
            ls_bapi_itemx-price_unit = 'X'.
            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
          ENDIF.

          IF <lfs_item>-delivery_date IS NOT INITIAL.
            ls_poschedule-po_item       = lv_po_item.
            ls_poschedule-sched_line    = '0001'.
            ls_poschedule-delivery_date = <lfs_item>-delivery_date.

            ls_poschedulex-po_item       = lv_po_item.
            ls_poschedulex-sched_line    = '0001'.
            ls_poschedulex-po_itemx      = 'X'.
            ls_poschedulex-sched_linex   = 'X'.
            ls_poschedulex-delivery_date = 'X'.

            lv_has_po_change = abap_true.
            lv_item_changed = abap_true.
            lv_schedule_changed = abap_true.
          ENDIF.

          IF lv_schedule_changed = abap_true.
            APPEND ls_poschedule TO lt_poschedule.
            APPEND ls_poschedulex TO lt_poschedulex.
          ENDIF.

          IF lv_item_changed = abap_true.
            APPEND ls_bapi_item TO lt_bapi_item.
            APPEND ls_bapi_itemx TO lt_bapi_itemx.
          ENDIF.

        ENDLOOP.

        IF lv_has_po_change = abap_false AND lv_has_email_change = abap_false.
          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = 'No update data provided'(012)
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.

        IF lv_has_po_change = abap_true.
          CALL FUNCTION 'BAPI_PO_CHANGE'
            EXPORTING
              purchaseorder = lv_existing_po
              poheader      = ls_header
              poheaderx     = ls_headerx
            TABLES
              poitem        = lt_bapi_item
              poitemx       = lt_bapi_itemx
              poschedule    = lt_poschedule
              poschedulex   = lt_poschedulex
              pocond        = lt_pocond
              pocondx       = lt_pocondx
              return        = lt_return.
        ENDIF.

      ENDIF.

*---------------------------------------------------------------------*
* Collect BAPI messages
*---------------------------------------------------------------------*
      LOOP AT lt_return ASSIGNING <lfs_return>.
        IF <lfs_return>-message IS NOT INITIAL.

          IF <lfs_return>-type IS INITIAL.
            lv_msg_type = 'I'.
          ELSE.
            lv_msg_type = <lfs_return>-type.
          ENDIF.

          lo_msg->add_message_text_only(
            iv_msg_type = lv_msg_type
            iv_msg_text = <lfs_return>-message
          ).
        ENDIF.
      ENDLOOP.

      IF line_exists( lt_return[ type = 'E' ] )
         OR line_exists( lt_return[ type = 'A' ] )
         OR line_exists( lt_return[ type = 'X' ] ).

        CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

        RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
          EXPORTING
            message_container = lo_msg.
      ENDIF.

      IF lv_result_po IS INITIAL.
        CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

        lo_msg->add_message_text_only(
          iv_msg_type = 'E'
          iv_msg_text = 'PO was not created or updated'(013)
        ).

        RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
          EXPORTING
            message_container = lo_msg.
      ENDIF.

*---------------------------------------------------------------------*
* Save requester email into custom table
*---------------------------------------------------------------------*
      IF lv_requester_email IS NOT INITIAL.
        CLEAR ls_email_map.
        ls_email_map-po_number       = lv_result_po.
        ls_email_map-requester_email = lv_requester_email.

        MODIFY zpo_email_map FROM ls_email_map.

        IF sy-subrc <> 0.
          CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

          lo_msg->add_message_text_only(
            iv_msg_type = 'E'
            iv_msg_text = 'Failed to save requester email into ZPO_EMAIL_MAP'(014)
          ).

          RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
            EXPORTING
              message_container = lo_msg.
        ENDIF.
      ENDIF.

      CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
        EXPORTING
          wait = 'X'.

*---------------------------------------------------------------------*
* Build response
*---------------------------------------------------------------------*
      CLEAR ls_response.

      SELECT
        FROM ekko AS a
        LEFT OUTER JOIN zpo_email_map AS b
          ON b~po_number = a~ebeln
        FIELDS
          a~ebeln           AS po_number,
          a~bukrs           AS comp_code,
          a~bsart           AS doc_type,
          a~lifnr           AS vendor,
          a~ekorg           AS purch_org,
          a~ekgrp           AS pur_group,
          a~waers           AS currency,
          b~requester_email AS requester_email
        WHERE a~ebeln = @lv_result_po
        INTO CORRESPONDING FIELDS OF @ls_response
        UP TO 1 ROWS.
      ENDSELECT.

      IF sy-subrc <> 0.
        MOVE-CORRESPONDING ls_deep TO ls_response ##ENH_OK.
        ls_response-po_number = lv_result_po.
        ls_response-requester_email = lv_requester_email.
      ENDIF.

      IF ls_response-requester_email IS NOT INITIAL.
        TRANSLATE ls_response-requester_email TO LOWER CASE.
      ENDIF.

      copy_data_to_ref(
        EXPORTING
          is_data = ls_response
        CHANGING
          cr_data = er_deep_entity
      ).

    CATCH /iwbep/cx_mgw_busi_exception INTO lx_busi.
      RAISE EXCEPTION lx_busi.

    CATCH cx_root INTO lx_root.

      lv_err_text = lx_root->get_text( ).

      IF lv_err_text IS INITIAL.
        lv_err_text = 'Unhandled backend exception in CREATE_DEEP_ENTITY'(015).
      ENDIF.

      lo_msg->add_message_text_only(
        iv_msg_type = 'E'
        iv_msg_text = lv_err_text
      ).

      RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
        EXPORTING
          message_container = lo_msg.

  ENDTRY.

ENDMETHOD.


METHOD taskitemset_update_entity.

  DATA:
    lo_msg TYPE REF TO /iwbep/if_message_container.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

  lo_msg->add_message_text_only(
    iv_msg_type = 'E'
    iv_msg_text = 'Direct update on TaskItemSet not supported. Use POST /TaskSet for create or item changes.'(018)
  ).

  RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
    EXPORTING
      message_container = lo_msg.

ENDMETHOD.


METHOD taskitemset_get_entityset.

  DATA:
    lt_item TYPE STANDARD TABLE OF zcl_z_task_api_mpc=>ts_taskitem WITH DEFAULT KEY,
    lv_po   TYPE ebeln,
    ls_key  TYPE /iwbep/s_mgw_name_value_pair,
    lo_msg  TYPE REF TO /iwbep/if_message_container.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

  READ TABLE it_key_tab INTO ls_key
    WITH KEY name = 'PoNumber'.

  IF sy-subrc = 0.
    lv_po = ls_key-value.
  ENDIF.

  IF lv_po IS INITIAL.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PoNumber is required'(020)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

  CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
    EXPORTING
      input  = lv_po
    IMPORTING
      output = lv_po.

* Pragma cho warning "work area has more fields than filled"
  SELECT
    FROM ekpo
    FIELDS
      ebeln AS po_number,
      ebelp AS po_item,
      txz01 AS short_text,
      matnr AS material,
      werks AS plant,
      menge AS quantity,
      meins AS po_unit,
      netpr AS net_price,
      peinh AS price_unit
    WHERE ebeln = @lv_po
    ORDER BY ebelp
    INTO CORRESPONDING FIELDS OF TABLE @lt_item ##TOO_MANY_ITAB_FIELDS.

  et_entityset = lt_item.

ENDMETHOD.


METHOD taskitemset_create_entity.

  DATA:
    lo_msg TYPE REF TO /iwbep/if_message_container.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

  lo_msg->add_message_text_only(
    iv_msg_type = 'E'
    iv_msg_text = 'Direct create on TaskItemSet is not supported. Use POST /TaskSet with inline TaskItemSet'(017)
  ).

  RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
    EXPORTING
      message_container = lo_msg.

ENDMETHOD.


METHOD taskset_get_entity.

  TYPES:
    BEGIN OF lty_open_wi,
      wi_id   TYPE sww_wiid,
      wi_stat TYPE swwwihead-wi_stat,
      done_on TYPE sww_aed,
      task    TYPE sww_task,
    END OF lty_open_wi,
    lty_t_open_wi TYPE STANDARD TABLE OF lty_open_wi WITH DEFAULT KEY,

    BEGIN OF lty_hist_wi,
      wi_id   TYPE sww_wiid,
      wi_stat TYPE swwwihead-wi_stat,
      done_on TYPE sww_aed,
      task    TYPE sww_task,
    END OF lty_hist_wi,
    lty_t_hist_wi TYPE STANDARD TABLE OF lty_hist_wi WITH DEFAULT KEY,

    BEGIN OF lty_release,
      frggr TYPE frggr,
      frgrl TYPE frgrl,
    END OF lty_release.

* Use PENDING (not READY) to avoid char-1 collision with REJECTED
* if API field gets truncated. P / A / R are unique first chars.
  CONSTANTS:
    lc_status_pending  TYPE string VALUE 'PENDING',
    lc_status_approved TYPE string VALUE 'APPROVED',
    lc_status_rejected TYPE string VALUE 'REJECTED'.

  DATA:
    lv_po            TYPE ebeln,
    ls_task          TYPE zcl_z_task_api_mpc=>ts_task,
    ls_key           TYPE /iwbep/s_mgw_name_value_pair,
    lo_msg           TYPE REF TO /iwbep/if_message_container,
    lt_open_wi       TYPE lty_t_open_wi,
    ls_open_wi       TYPE lty_open_wi,
    lt_hist_wi       TYPE lty_t_hist_wi,
    lt_container     TYPE STANDARD TABLE OF swr_cont WITH DEFAULT KEY,
    lv_decision      TYPE string,
    lv_decision_norm TYPE string,
    lv_frggr         TYPE frggr,
    lv_frgrl         TYPE frgrl,
    ls_release       TYPE lty_release.

  FIELD-SYMBOLS:
    <lfs_hist_wi>   TYPE lty_hist_wi,
    <lfs_container> TYPE swr_cont.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

*---------------------------------------------------------------------*
* 1. GET KEY
*---------------------------------------------------------------------*
  READ TABLE it_key_tab INTO ls_key
    WITH KEY name = 'PoNumber'.

  IF sy-subrc = 0.
    lv_po = ls_key-value.
  ENDIF.

*---------------------------------------------------------------------*
* 2. CHECK INPUT
*---------------------------------------------------------------------*
  IF lv_po IS INITIAL.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PO number is required'(001)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* 3. FORMAT PO
*---------------------------------------------------------------------*
  CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
    EXPORTING
      input  = lv_po
    IMPORTING
      output = lv_po.

*---------------------------------------------------------------------*
* 4. GET PO HEADER + REQUESTER EMAIL
*---------------------------------------------------------------------*
  CLEAR ls_task.

  SELECT
    FROM ekko AS a
    LEFT OUTER JOIN zpo_email_map AS b
      ON b~po_number = a~ebeln
    FIELDS
      a~ebeln           AS po_number,
      a~bukrs           AS comp_code,
      a~bsart           AS doc_type,
      a~lifnr           AS vendor,
      a~ekorg           AS purch_org,
      a~ekgrp           AS pur_group,
      a~waers           AS currency,
      b~requester_email AS requester_email
    WHERE a~ebeln = @lv_po
    INTO CORRESPONDING FIELDS OF @ls_task
    UP TO 1 ROWS.
  ENDSELECT.

  IF sy-subrc <> 0.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PO not found'(016)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

  IF ls_task-requester_email IS NOT INITIAL.
    TRANSLATE ls_task-requester_email TO LOWER CASE.
  ENDIF.

*---------------------------------------------------------------------*
* 4b. READ RELEASE CONTROL FIELDS
*---------------------------------------------------------------------*
  CLEAR ls_release.
  SELECT SINGLE
    FROM ekko
    FIELDS
      frggr,
      frgrl
    WHERE ebeln = @lv_po
    INTO CORRESPONDING FIELDS OF @ls_release.

  lv_frggr = ls_release-frggr.
  lv_frgrl = ls_release-frgrl.

*---------------------------------------------------------------------*
* 5. CHECK ACTIVE TS* WORK ITEM (HIGHEST PRIORITY)
*---------------------------------------------------------------------*
  CLEAR:
    lt_open_wi,
    ls_open_wi,
    lt_hist_wi,
    lt_container,
    lv_decision.

  SELECT
    head~wi_id      AS wi_id,
    head~wi_stat    AS wi_stat,
    head~wi_aed     AS done_on,
    head~wi_rh_task AS task
    FROM sww_wi2obj AS obj
    INNER JOIN swwwihead AS head
      ON head~wi_id = obj~wi_id
    WHERE obj~instid       = @lv_po
      AND head~wi_rh_task LIKE 'TS%'
      AND ( head~wi_stat = 'READY'
         OR head~wi_stat = 'STARTED'
         OR head~wi_stat = 'SELECTED'
         OR head~wi_stat = 'WAITING' )
    INTO TABLE @lt_open_wi.

  IF lt_open_wi IS NOT INITIAL.

    SORT lt_open_wi BY wi_id DESCENDING.
    DELETE ADJACENT DUPLICATES FROM lt_open_wi COMPARING wi_id.
    SORT lt_open_wi BY done_on DESCENDING wi_id DESCENDING.

    READ TABLE lt_open_wi INTO ls_open_wi INDEX 1.
    IF sy-subrc = 0.
* Active workflow item found -> PENDING (was READY)
      ls_task-instanceid = ls_open_wi-wi_id.
      ls_task-status     = lc_status_pending.

      er_entity = ls_task.
      RETURN.
    ENDIF.

  ENDIF.

*---------------------------------------------------------------------*
* 6. NO ACTIVE ITEM -> CHECK FRGRL FIRST (RE-RELEASE PENDING)
*---------------------------------------------------------------------*
  ls_task-instanceid = '000000'.
  ls_task-status     = lc_status_pending.

  IF lv_frgrl = 'X'.
* PO modified after approval -> need re-release -> PENDING
    er_entity = ls_task.
    RETURN.
  ENDIF.

*---------------------------------------------------------------------*
* 7. CHECK WORKFLOW HISTORY DECISION
*---------------------------------------------------------------------*
  SELECT
    head~wi_id      AS wi_id,
    head~wi_stat    AS wi_stat,
    head~wi_aed     AS done_on,
    head~wi_rh_task AS task
    FROM sww_wi2obj AS obj
    INNER JOIN swwwihead AS head
      ON head~wi_id = obj~wi_id
    WHERE obj~instid       = @lv_po
      AND head~wi_rh_task LIKE 'TS%'
      AND head~wi_stat     = 'COMPLETED'
    INTO TABLE @lt_hist_wi.

  IF lt_hist_wi IS NOT INITIAL.

    SORT lt_hist_wi BY wi_id DESCENDING.
    DELETE ADJACENT DUPLICATES FROM lt_hist_wi COMPARING wi_id.
    SORT lt_hist_wi BY done_on DESCENDING wi_id DESCENDING.

    LOOP AT lt_hist_wi ASSIGNING <lfs_hist_wi>.

      CLEAR:
        lt_container,
        lv_decision.

      CALL FUNCTION 'SAP_WAPI_READ_CONTAINER'
        EXPORTING
          workitem_id      = <lfs_hist_wi>-wi_id
        TABLES
          simple_container = lt_container
        EXCEPTIONS
          OTHERS           = 1.

      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.

      LOOP AT lt_container ASSIGNING <lfs_container>.
        IF <lfs_container>-element CP 'DECISION*'.
          lv_decision = <lfs_container>-value.
          EXIT.
        ENDIF.
      ENDLOOP.

      IF lv_decision IS NOT INITIAL.
        EXIT.
      ENDIF.

    ENDLOOP.

  ENDIF.

*---------------------------------------------------------------------*
* 8. NORMALIZE DECISION + APPLY STATUS
*---------------------------------------------------------------------*
  lv_decision_norm = lv_decision.
  TRANSLATE lv_decision_norm TO UPPER CASE.
  CONDENSE lv_decision_norm.

  IF lv_decision_norm = 'RELEASED'
     OR lv_decision_norm = 'APPROVED'
     OR lv_decision_norm = 'APPROVE'.
    ls_task-status = lc_status_approved.

  ELSEIF lv_decision_norm = 'REJECTED'
      OR lv_decision_norm = 'REJECT'
      OR lv_decision_norm = 'NOT_RELEASED'.
    ls_task-status = lc_status_rejected.

  ELSE.
* Empty / unknown decision -> DB fallback
    IF lv_frggr IS INITIAL.
* PO does not require release procedure -> APPROVED
      ls_task-status = lc_status_approved.
    ELSE.
* Has release procedure but no clear decision -> PENDING
      ls_task-status = lc_status_pending.
    ENDIF.
  ENDIF.

*---------------------------------------------------------------------*
* 9. RETURN
*---------------------------------------------------------------------*
  er_entity = ls_task.

ENDMETHOD.


METHOD taskset_get_entityset.

  TYPES:
    BEGIN OF lty_map,
      po_number       TYPE ebeln,
      requester_email TYPE ad_smtpadr,
    END OF lty_map,
    lty_t_map TYPE STANDARD TABLE OF lty_map WITH DEFAULT KEY,

    BEGIN OF lty_instid,
      instid TYPE sww_wi2obj-instid,
    END OF lty_instid,
    lty_t_instid TYPE STANDARD TABLE OF lty_instid WITH DEFAULT KEY,

    BEGIN OF lty_po_key,
      po_number TYPE ebeln,
    END OF lty_po_key,
    lty_t_po_key TYPE STANDARD TABLE OF lty_po_key WITH DEFAULT KEY,

    BEGIN OF lty_open_wi,
      po_number TYPE ebeln,
      wi_id     TYPE sww_wiid,
      wi_stat   TYPE swwwihead-wi_stat,
      done_on   TYPE sww_aed,
      task      TYPE sww_task,
    END OF lty_open_wi,
    lty_t_open_wi TYPE STANDARD TABLE OF lty_open_wi WITH DEFAULT KEY,

    BEGIN OF lty_hist_wi,
      po_number TYPE ebeln,
      wi_id     TYPE sww_wiid,
      wi_stat   TYPE swwwihead-wi_stat,
      done_on   TYPE sww_aed,
      task      TYPE sww_task,
    END OF lty_hist_wi,
    lty_t_hist_wi TYPE STANDARD TABLE OF lty_hist_wi WITH DEFAULT KEY,

    BEGIN OF lty_release,
      po_number TYPE ebeln,
      frggr     TYPE frggr,
      frgrl     TYPE frgrl,
    END OF lty_release,
    lty_t_release TYPE STANDARD TABLE OF lty_release WITH DEFAULT KEY,

    lty_t_ebeln   TYPE STANDARD TABLE OF ebeln WITH DEFAULT KEY,

    BEGIN OF lty_email_data,
      po_number       TYPE ebeln,
      requester_email TYPE ad_smtpadr,
    END OF lty_email_data,
    lty_t_email_data TYPE STANDARD TABLE OF lty_email_data WITH DEFAULT KEY.

* Use PENDING (not READY) to avoid char-1 collision with REJECTED
  CONSTANTS:
    lc_status_pending  TYPE string  VALUE 'PENDING',
    lc_status_approved TYPE string  VALUE 'APPROVED',
    lc_status_rejected TYPE string  VALUE 'REJECTED'.

  DATA:
    lt_filter_select_options TYPE /iwbep/t_mgw_select_option,
    ls_select_option         TYPE /iwbep/s_cod_select_option,
    lv_property              TYPE string,
    lv_po_number             TYPE ebeln,
    lv_requester_email       TYPE ad_smtpadr,
    ls_task                  TYPE zcl_z_task_api_mpc=>ts_task,
    lv_top                   TYPE i,
    lv_skip                  TYPE i,
    lv_total_count           TYPE i,
    lv_from_idx              TYPE sy-tabix,
    lv_to_idx                TYPE sy-tabix,
    lt_map                   TYPE lty_t_map,
    lt_map_page              TYPE lty_t_map,
    ls_map                   TYPE lty_map,
    lt_task_page             TYPE STANDARD TABLE OF zcl_z_task_api_mpc=>ts_task WITH DEFAULT KEY,
    lt_instid                TYPE lty_t_instid,
    lt_po_key                TYPE lty_t_po_key,
    lt_open_wi               TYPE lty_t_open_wi,
    ls_open_wi               TYPE lty_open_wi,
    lt_hist_wi               TYPE lty_t_hist_wi,
    lt_container             TYPE STANDARD TABLE OF swr_cont WITH DEFAULT KEY,
    lv_decision              TYPE string,
    lv_decision_norm         TYPE string,
    lt_release               TYPE lty_t_release,
    ls_release               TYPE lty_release,
    lt_email_keys            TYPE lty_t_ebeln,
    lt_email_data            TYPE lty_t_email_data,
    ls_email_data            TYPE lty_email_data.

  FIELD-SYMBOLS:
    <lfs_task>      TYPE zcl_z_task_api_mpc=>ts_task,
    <lfs_filter>    TYPE /iwbep/s_mgw_select_option,
    <lfs_map>       TYPE lty_map,
    <lfs_hist_wi>   TYPE lty_hist_wi,
    <lfs_container> TYPE swr_cont.

  CLEAR:
    et_entityset,
    lv_po_number,
    lv_requester_email,
    lv_total_count.

*---------------------------------------------------------------------*
* 0. PAGING
*---------------------------------------------------------------------*
  lv_top  = is_paging-top.
  lv_skip = is_paging-skip.

  IF lv_top IS INITIAL OR lv_top <= 0.
    lv_top = 20.
  ENDIF.

  IF lv_skip < 0.
    lv_skip = 0.
  ENDIF.

*---------------------------------------------------------------------*
* 1. READ FILTERS
*---------------------------------------------------------------------*
  lt_filter_select_options = it_filter_select_options.

  LOOP AT lt_filter_select_options ASSIGNING <lfs_filter>.

    CLEAR lv_property.
    lv_property = <lfs_filter>-property.
    TRANSLATE lv_property TO UPPER CASE.

    READ TABLE <lfs_filter>-select_options
      INTO ls_select_option INDEX 1.

    IF sy-subrc <> 0.
      CONTINUE.
    ENDIF.

    IF ls_select_option-sign   <> 'I'
       OR ls_select_option-option <> 'EQ'.
      CONTINUE.
    ENDIF.

    CASE lv_property.
      WHEN 'PONUMBER'.
        lv_po_number = ls_select_option-low.

        CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
          EXPORTING
            input  = lv_po_number
          IMPORTING
            output = lv_po_number.

      WHEN 'REQUESTEREMAIL'.
        lv_requester_email = ls_select_option-low.
        TRANSLATE lv_requester_email TO LOWER CASE.
    ENDCASE.

  ENDLOOP.

*---------------------------------------------------------------------*
* 2. FILTER BY REQUESTER EMAIL
*---------------------------------------------------------------------*
  IF lv_requester_email IS NOT INITIAL.

    IF lv_po_number IS NOT INITIAL.
      SELECT
        FROM zpo_email_map
        FIELDS
          po_number,
          requester_email
        WHERE po_number       = @lv_po_number
          AND requester_email = @lv_requester_email
        INTO TABLE @lt_map.
    ELSE.
      SELECT
        FROM zpo_email_map
        FIELDS
          po_number,
          requester_email
        WHERE requester_email = @lv_requester_email
        INTO TABLE @lt_map.
    ENDIF.

    IF lt_map IS INITIAL.
      es_response_context-inlinecount = 0.
      RETURN.
    ENDIF.

    SORT lt_map BY po_number DESCENDING.
    DELETE ADJACENT DUPLICATES FROM lt_map COMPARING po_number.

    lv_total_count = lines( lt_map ).

    lv_from_idx = lv_skip + 1.
    lv_to_idx   = lv_skip + lv_top.

    LOOP AT lt_map ASSIGNING <lfs_map> FROM lv_from_idx TO lv_to_idx.
      APPEND <lfs_map> TO lt_map_page.
    ENDLOOP.

    IF lt_map_page IS INITIAL.
      es_response_context-inlinecount = lv_total_count.
      RETURN.
    ENDIF.

    SELECT
      FROM ekko
      FIELDS
        ebeln AS po_number,
        bukrs AS comp_code,
        bsart AS doc_type,
        lifnr AS vendor,
        ekorg AS purch_org,
        ekgrp AS pur_group,
        waers AS currency
      FOR ALL ENTRIES IN @lt_map_page
      WHERE ebeln = @lt_map_page-po_number
      INTO CORRESPONDING FIELDS OF TABLE @et_entityset ##TOO_MANY_ITAB_FIELDS.

    SORT et_entityset BY po_number DESCENDING.
    SORT lt_map_page  BY po_number.

    LOOP AT et_entityset ASSIGNING <lfs_task>.
      READ TABLE lt_map_page INTO ls_map
        WITH KEY po_number = <lfs_task>-po_number
        BINARY SEARCH.
      IF sy-subrc = 0.
        <lfs_task>-requester_email = ls_map-requester_email.
        TRANSLATE <lfs_task>-requester_email TO LOWER CASE.
      ENDIF.
    ENDLOOP.

*---------------------------------------------------------------------*
* 3. FILTER BY PO NUMBER ONLY
*---------------------------------------------------------------------*
  ELSEIF lv_po_number IS NOT INITIAL.

    CLEAR ls_task.

    SELECT
      FROM ekko AS a
      LEFT OUTER JOIN zpo_email_map AS b
        ON b~po_number = a~ebeln
      FIELDS
        a~ebeln           AS po_number,
        a~bukrs           AS comp_code,
        a~bsart           AS doc_type,
        a~lifnr           AS vendor,
        a~ekorg           AS purch_org,
        a~ekgrp           AS pur_group,
        a~waers           AS currency,
        b~requester_email AS requester_email
      WHERE a~ebeln = @lv_po_number
      INTO CORRESPONDING FIELDS OF @ls_task
      UP TO 1 ROWS.
    ENDSELECT.

    IF sy-subrc = 0.
      IF ls_task-requester_email IS NOT INITIAL.
        TRANSLATE ls_task-requester_email TO LOWER CASE.
      ENDIF.
      APPEND ls_task TO et_entityset.
      lv_total_count = 1.
    ELSE.
      lv_total_count = 0.
    ENDIF.

*---------------------------------------------------------------------*
* 4. DEFAULT LIST (optimized - return ALL POs)
*---------------------------------------------------------------------*
  ELSE.

* COUNT bằng primary key (EBELN) thay vì COUNT(*)
* Total count = TOÀN BỘ PO trong EKKO (không cắt bằng date filter)
    SELECT COUNT( ebeln )
      FROM ekko
      INTO @lv_total_count.

    CLEAR lt_task_page.

* Pagination tại DB level - OFFSET + UP TO
* Lấy đúng [skip+1 .. skip+top] rows, không fetch dư rồi xóa
* Bỏ JOIN với ZPO_EMAIL_MAP - lookup email riêng ở step sau
* (giúp main query nhanh hơn, không phải JOIN cho mọi row)
    SELECT
      FROM ekko
      FIELDS
        ebeln AS po_number,
        bukrs AS comp_code,
        bsart AS doc_type,
        lifnr AS vendor,
        ekorg AS purch_org,
        ekgrp AS pur_group,
        waers AS currency
      ORDER BY ebeln DESCENDING
      INTO CORRESPONDING FIELDS OF TABLE @lt_task_page
      OFFSET @lv_skip
      UP TO @lv_top ROWS ##TOO_MANY_ITAB_FIELDS.

* Email enrichment qua FOR ALL ENTRIES
* Chỉ lookup email cho TOP rows đã page, không full table
    IF lt_task_page IS NOT INITIAL.

      CLEAR lt_email_keys.
      LOOP AT lt_task_page ASSIGNING <lfs_task>.
        APPEND <lfs_task>-po_number TO lt_email_keys.
      ENDLOOP.

      IF lt_email_keys IS NOT INITIAL.
        CLEAR lt_email_data.
        SELECT
          FROM zpo_email_map
          FIELDS
            po_number,
            requester_email
          FOR ALL ENTRIES IN @lt_email_keys
          WHERE po_number = @lt_email_keys-table_line
          INTO CORRESPONDING FIELDS OF TABLE @lt_email_data.

        SORT lt_email_data BY po_number.
      ENDIF.

      LOOP AT lt_task_page ASSIGNING <lfs_task>.
        CLEAR ls_email_data.
        READ TABLE lt_email_data INTO ls_email_data
          WITH KEY po_number = <lfs_task>-po_number
          BINARY SEARCH.

        IF sy-subrc = 0.
          <lfs_task>-requester_email = ls_email_data-requester_email.
          IF <lfs_task>-requester_email IS NOT INITIAL.
            TRANSLATE <lfs_task>-requester_email TO LOWER CASE.
          ENDIF.
        ENDIF.
      ENDLOOP.

    ENDIF.

    et_entityset = lt_task_page.

  ENDIF.

*---------------------------------------------------------------------*
* 5. ENRICH INSTANCEID + STATUS
*---------------------------------------------------------------------*
  IF et_entityset IS NOT INITIAL.

    CLEAR:
      lt_instid,
      lt_po_key.

    LOOP AT et_entityset ASSIGNING <lfs_task>.
      APPEND VALUE #( instid    = <lfs_task>-po_number ) TO lt_instid.
      APPEND VALUE #( po_number = <lfs_task>-po_number ) TO lt_po_key.
    ENDLOOP.

    SORT lt_instid BY instid.
    DELETE ADJACENT DUPLICATES FROM lt_instid COMPARING instid.

    SORT lt_po_key BY po_number.
    DELETE ADJACENT DUPLICATES FROM lt_po_key COMPARING po_number.

*---------------------------------------------------------------------*
* 5a. BULK READ RELEASE CONTROL FIELDS
*---------------------------------------------------------------------*
    CLEAR lt_release.

    SELECT
      FROM ekko
      FIELDS
        ebeln AS po_number,
        frggr,
        frgrl
      FOR ALL ENTRIES IN @lt_po_key
      WHERE ebeln = @lt_po_key-po_number
      INTO TABLE @lt_release.

    SORT lt_release BY po_number.

*---------------------------------------------------------------------*
* 5b. ACTIVE WORK ITEMS
*---------------------------------------------------------------------*
    CLEAR lt_open_wi.

    SELECT
      obj~instid      AS po_number,
      head~wi_id      AS wi_id,
      head~wi_stat    AS wi_stat,
      head~wi_aed     AS done_on,
      head~wi_rh_task AS task
      FROM sww_wi2obj AS obj
      INNER JOIN swwwihead AS head
        ON head~wi_id = obj~wi_id
      FOR ALL ENTRIES IN @lt_instid
      WHERE obj~instid       = @lt_instid-instid
        AND head~wi_rh_task LIKE 'TS%'
        AND ( head~wi_stat = 'READY'
           OR head~wi_stat = 'STARTED'
           OR head~wi_stat = 'SELECTED'
           OR head~wi_stat = 'WAITING' )
      INTO TABLE @lt_open_wi.

    IF lt_open_wi IS NOT INITIAL.
      SORT lt_open_wi BY po_number wi_id DESCENDING.
      DELETE ADJACENT DUPLICATES FROM lt_open_wi COMPARING po_number wi_id.

      SORT lt_open_wi BY po_number done_on DESCENDING wi_id DESCENDING.
      DELETE ADJACENT DUPLICATES FROM lt_open_wi COMPARING po_number.

      SORT lt_open_wi BY po_number.
    ENDIF.

*---------------------------------------------------------------------*
* 5c. HISTORY WORK ITEMS (chỉ COMPLETED)
*---------------------------------------------------------------------*
    CLEAR lt_hist_wi.

    SELECT
      obj~instid      AS po_number,
      head~wi_id      AS wi_id,
      head~wi_stat    AS wi_stat,
      head~wi_aed     AS done_on,
      head~wi_rh_task AS task
      FROM sww_wi2obj AS obj
      INNER JOIN swwwihead AS head
        ON head~wi_id = obj~wi_id
      FOR ALL ENTRIES IN @lt_instid
      WHERE obj~instid       = @lt_instid-instid
        AND head~wi_rh_task LIKE 'TS%'
        AND head~wi_stat     = 'COMPLETED'
      INTO TABLE @lt_hist_wi.

    IF lt_hist_wi IS NOT INITIAL.
      SORT lt_hist_wi BY po_number wi_id DESCENDING.
      DELETE ADJACENT DUPLICATES FROM lt_hist_wi COMPARING po_number wi_id.

      SORT lt_hist_wi BY po_number done_on DESCENDING wi_id DESCENDING.
    ENDIF.

*---------------------------------------------------------------------*
* 5d. APPLY STATUS LOGIC FOR EACH PO
*---------------------------------------------------------------------*
    LOOP AT et_entityset ASSIGNING <lfs_task>.

      <lfs_task>-instanceid = '000000'.
      <lfs_task>-status     = lc_status_pending.

* 1. Active workflow item -> PENDING (highest priority)
      READ TABLE lt_open_wi INTO ls_open_wi
        WITH KEY po_number = <lfs_task>-po_number
        BINARY SEARCH.

      IF sy-subrc = 0.
        <lfs_task>-instanceid = ls_open_wi-wi_id.
        <lfs_task>-status     = lc_status_pending.
        CONTINUE.
      ENDIF.

* 2. Read release control for this PO
      CLEAR ls_release.
      READ TABLE lt_release INTO ls_release
        WITH KEY po_number = <lfs_task>-po_number
        BINARY SEARCH.

* 3. FRGRL = 'X' -> re-release pending after change -> PENDING
      IF ls_release-frgrl = 'X'.
        <lfs_task>-status = lc_status_pending.
        CONTINUE.
      ENDIF.

* 4. Read DECISION from completed workflow history
      CLEAR lv_decision.

      LOOP AT lt_hist_wi ASSIGNING <lfs_hist_wi>
        WHERE po_number = <lfs_task>-po_number.

        CLEAR:
          lt_container,
          lv_decision.

        CALL FUNCTION 'SAP_WAPI_READ_CONTAINER'
          EXPORTING
            workitem_id      = <lfs_hist_wi>-wi_id
          TABLES
            simple_container = lt_container
          EXCEPTIONS
            OTHERS           = 1.

        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.

        LOOP AT lt_container ASSIGNING <lfs_container>.
          IF <lfs_container>-element CP 'DECISION*'.
            lv_decision = <lfs_container>-value.
            EXIT.
          ENDIF.
        ENDLOOP.

        IF lv_decision IS NOT INITIAL.
          EXIT.
        ENDIF.

      ENDLOOP.

* 5. Normalize and map decision -> clean status
      lv_decision_norm = lv_decision.
      TRANSLATE lv_decision_norm TO UPPER CASE.
      CONDENSE lv_decision_norm.

      IF lv_decision_norm = 'RELEASED'
         OR lv_decision_norm = 'APPROVED'
         OR lv_decision_norm = 'APPROVE'.
        <lfs_task>-status = lc_status_approved.

      ELSEIF lv_decision_norm = 'REJECTED'
          OR lv_decision_norm = 'REJECT'
          OR lv_decision_norm = 'NOT_RELEASED'.
        <lfs_task>-status = lc_status_rejected.

      ELSE.
* Empty / unknown decision -> DB fallback
        IF ls_release-frggr IS INITIAL.
          <lfs_task>-status = lc_status_approved.
        ELSE.
          <lfs_task>-status = lc_status_pending.
        ENDIF.
      ENDIF.

    ENDLOOP.

  ENDIF.

  es_response_context-inlinecount = lv_total_count.

ENDMETHOD.


METHOD taskset_create_entity.

  DATA:
    lo_msg TYPE REF TO /iwbep/if_message_container.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

  lo_msg->add_message_text_only(
    iv_msg_type = 'E'
    iv_msg_text = 'Use deep insert: POST /TaskSet with inline TaskItemSet'(019)
  ).

  RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
    EXPORTING
      message_container = lo_msg.

ENDMETHOD.


METHOD /iwbep/if_mgw_appl_srv_runtime~execute_action.

  TYPES:
    BEGIN OF lty_wi_chk,
      wi_id   TYPE sww_wiid,
      wi_stat TYPE swwwihead-wi_stat,
      done_on TYPE sww_aed,
    END OF lty_wi_chk,
    lty_t_wi_chk TYPE STANDARD TABLE OF lty_wi_chk WITH DEFAULT KEY,

    BEGIN OF lty_release_chk,
      frggr TYPE frggr,
      frgrl TYPE frgrl,
    END OF lty_release_chk.

  CONSTANTS:
    lc_rel_code TYPE frgco VALUE '02'.

  DATA:
    lv_po_raw       TYPE string,
    lv_po           TYPE ebeln,
    lv_po_len       TYPE i,
    lv_po_last_idx  TYPE i,
    lv_po_inner_len TYPE i,
    lv_exists       TYPE abap_bool,
    lt_return       TYPE STANDARD TABLE OF bapiret2 WITH DEFAULT KEY,
    ls_param        TYPE /iwbep/s_mgw_name_value_pair,
    ls_release_chk  TYPE lty_release_chk.

  DATA:
    lv_current_status TYPE string,
    lv_decision       TYPE string,
    lv_decision_norm  TYPE string,
    lt_active_wi      TYPE lty_t_wi_chk,
    lt_hist_wi        TYPE lty_t_wi_chk,
    lt_container      TYPE STANDARD TABLE OF swr_cont WITH DEFAULT KEY.

  DATA:
    lo_msg TYPE REF TO /iwbep/if_message_container.

  FIELD-SYMBOLS:
    <lfs_return>    TYPE bapiret2,
    <lfs_hist_wi>   TYPE lty_wi_chk,
    <lfs_container> TYPE swr_cont.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

*--- GET PARAM
  CLEAR ls_param.
  READ TABLE it_parameter INTO ls_param
    WITH KEY name = 'PoNumber'.

  IF sy-subrc = 0.
    lv_po_raw = ls_param-value.
  ENDIF.

*--- NORMALIZE / REMOVE WRAPPING QUOTES
  SHIFT lv_po_raw LEFT  DELETING LEADING  space.
  SHIFT lv_po_raw RIGHT DELETING TRAILING space.
  lv_po_len = strlen( lv_po_raw ).

  IF lv_po_len >= 2.
    lv_po_last_idx = lv_po_len - 1.
    IF lv_po_raw+0(1) = ''''
       AND lv_po_raw+lv_po_last_idx(1) = ''''.
      lv_po_inner_len = lv_po_len - 2.
      lv_po_raw       = lv_po_raw+1(lv_po_inner_len).
      SHIFT lv_po_raw LEFT  DELETING LEADING  space.
      SHIFT lv_po_raw RIGHT DELETING TRAILING space.
    ENDIF.
  ENDIF.

*--- VALIDATE PO NUMBER
  IF lv_po_raw IS INITIAL.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PO number is required'(001)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

  IF strlen( lv_po_raw ) <> 10
     OR lv_po_raw CN '0123456789'.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'Invalid PO number format. PO must contain exactly 10 digits.'(002)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

  lv_po = lv_po_raw.

  CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
    EXPORTING
      input  = lv_po
    IMPORTING
      output = lv_po.

*---------------------------------------------------------------------*
* CHECK PO EXISTS
*---------------------------------------------------------------------*
  CLEAR lv_exists.
  SELECT SINGLE @abap_true
    FROM ekko
    WHERE ebeln = @lv_po
    INTO @lv_exists.

  IF lv_exists <> abap_true.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PO not found'(016)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* COMPUTE CURRENT STATUS (PENDING / APPROVED / REJECTED)
*---------------------------------------------------------------------*
  CLEAR ls_release_chk.
  SELECT SINGLE
    frggr,
    frgrl
    FROM ekko
    WHERE ebeln = @lv_po
    INTO CORRESPONDING FIELDS OF @ls_release_chk.

  CLEAR:
    lt_active_wi,
    lt_hist_wi,
    lv_decision,
    lv_decision_norm,
    lv_current_status.

* Active TS* workflow -> PENDING
  SELECT
    head~wi_id      AS wi_id,
    head~wi_stat    AS wi_stat,
    head~wi_aed     AS done_on
    FROM sww_wi2obj AS obj
    INNER JOIN swwwihead AS head
      ON head~wi_id = obj~wi_id
    WHERE obj~instid       = @lv_po
      AND head~wi_rh_task LIKE 'TS%'
      AND ( head~wi_stat = 'READY'
         OR head~wi_stat = 'STARTED'
         OR head~wi_stat = 'SELECTED'
         OR head~wi_stat = 'WAITING' )
    INTO TABLE @lt_active_wi.

  IF lt_active_wi IS NOT INITIAL.
    lv_current_status = 'PENDING'.

  ELSEIF ls_release_chk-frgrl = 'X'.
    lv_current_status = 'PENDING'.

  ELSE.
* Read latest DECISION from completed workflow history
    SELECT
      head~wi_id      AS wi_id,
      head~wi_stat    AS wi_stat,
      head~wi_aed     AS done_on
      FROM sww_wi2obj AS obj
      INNER JOIN swwwihead AS head
        ON head~wi_id = obj~wi_id
      WHERE obj~instid       = @lv_po
        AND head~wi_rh_task LIKE 'TS%'
        AND head~wi_stat     = 'COMPLETED'
      INTO TABLE @lt_hist_wi.

    IF lt_hist_wi IS NOT INITIAL.
      SORT lt_hist_wi BY wi_id DESCENDING.
      DELETE ADJACENT DUPLICATES FROM lt_hist_wi COMPARING wi_id.
      SORT lt_hist_wi BY done_on DESCENDING wi_id DESCENDING.

      LOOP AT lt_hist_wi ASSIGNING <lfs_hist_wi>.
        CLEAR:
          lt_container,
          lv_decision.

        CALL FUNCTION 'SAP_WAPI_READ_CONTAINER'
          EXPORTING
            workitem_id      = <lfs_hist_wi>-wi_id
          TABLES
            simple_container = lt_container
          EXCEPTIONS
            OTHERS           = 1.

        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.

        LOOP AT lt_container ASSIGNING <lfs_container>.
          IF <lfs_container>-element CP 'DECISION*'.
            lv_decision = <lfs_container>-value.
            EXIT.
          ENDIF.
        ENDLOOP.

        IF lv_decision IS NOT INITIAL.
          EXIT.
        ENDIF.
      ENDLOOP.
    ENDIF.

    lv_decision_norm = lv_decision.
    TRANSLATE lv_decision_norm TO UPPER CASE.
    CONDENSE lv_decision_norm.

    IF lv_decision_norm = 'RELEASED'
       OR lv_decision_norm = 'APPROVED'
       OR lv_decision_norm = 'APPROVE'.
      lv_current_status = 'APPROVED'.

    ELSEIF lv_decision_norm = 'REJECTED'
        OR lv_decision_norm = 'REJECT'
        OR lv_decision_norm = 'NOT_RELEASED'.
      lv_current_status = 'REJECTED'.

    ELSE.
      IF ls_release_chk-frggr IS INITIAL.
        lv_current_status = 'APPROVED'.
      ELSE.
        lv_current_status = 'PENDING'.
      ENDIF.
    ENDIF.
  ENDIF.

*---------------------------------------------------------------------*
* BLOCK ACTION IF PO IS ALREADY FINALIZED
*---------------------------------------------------------------------*
  IF iv_action_name = 'ApprovePO'.

    IF lv_current_status = 'APPROVED'.
      lo_msg->add_message_text_only(
        iv_msg_type = 'E'
        iv_msg_text = 'PO is already approved. Cannot approve again.'(023)
      ).

      RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
        EXPORTING
          message_container = lo_msg.
    ENDIF.

    IF lv_current_status = 'REJECTED'.
      lo_msg->add_message_text_only(
        iv_msg_type = 'E'
        iv_msg_text = 'PO is rejected. Cannot approve a rejected PO.'(024)
      ).

      RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
        EXPORTING
          message_container = lo_msg.
    ENDIF.

  ELSEIF iv_action_name = 'RejectPO'.

    IF lv_current_status = 'REJECTED'.
      lo_msg->add_message_text_only(
        iv_msg_type = 'E'
        iv_msg_text = 'PO is already rejected. Cannot reject again.'(025)
      ).

      RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
        EXPORTING
          message_container = lo_msg.
    ENDIF.

    IF lv_current_status = 'APPROVED'.
      lo_msg->add_message_text_only(
        iv_msg_type = 'E'
        iv_msg_text = 'PO is approved. Cannot reject an approved PO.'(026)
      ).

      RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
        EXPORTING
          message_container = lo_msg.
    ENDIF.

  ENDIF.

*---------------------------------------------------------------------*
* APPROVE
*---------------------------------------------------------------------*
  IF iv_action_name = 'ApprovePO'.
    CALL FUNCTION 'BAPI_PO_RELEASE'
      EXPORTING
        purchaseorder = lv_po
        po_rel_code   = lc_rel_code
      TABLES
        return        = lt_return.

*---------------------------------------------------------------------*
* REJECT
*---------------------------------------------------------------------*
  ELSEIF iv_action_name = 'RejectPO'.
    CALL FUNCTION 'BAPI_PO_RESET_RELEASE'
      EXPORTING
        purchaseorder = lv_po
        po_rel_code   = lc_rel_code
      TABLES
        return        = lt_return.

  ELSE.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = |{ 'Unsupported action:'(021) } { iv_action_name }|
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* CHECK BAPI ERROR
*---------------------------------------------------------------------*
  LOOP AT lt_return ASSIGNING <lfs_return>
    WHERE type = 'E'
       OR type = 'A'
       OR type = 'X'.

    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = <lfs_return>-message
    ).

    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDLOOP.

*---------------------------------------------------------------------*
* COMMIT
*---------------------------------------------------------------------*
  CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
    EXPORTING
      wait = 'X'.

ENDMETHOD.


METHOD taskset_update_entity.

  TYPES:
    BEGIN OF lty_wi_chk,
      wi_id   TYPE sww_wiid,
      wi_stat TYPE swwwihead-wi_stat,
      done_on TYPE sww_aed,
    END OF lty_wi_chk,
    lty_t_wi_chk TYPE STANDARD TABLE OF lty_wi_chk WITH DEFAULT KEY,

    BEGIN OF lty_release_chk,
      frggr TYPE frggr,
      frgrl TYPE frgrl,
    END OF lty_release_chk.

  DATA:
    ls_task           TYPE zstr_task,
    ls_response       TYPE zcl_z_task_api_mpc=>ts_task,
    lv_input_po       TYPE ebeln,
    lv_msg_type       TYPE symsgty,
    lv_exists         TYPE abap_bool,
    lv_vendor         TYPE lifnr,
    lv_current_status TYPE string,
    lv_decision       TYPE string,
    lv_decision_norm  TYPE string,
    lt_active_wi      TYPE lty_t_wi_chk,
    lt_hist_wi        TYPE lty_t_wi_chk,
    lt_container      TYPE STANDARD TABLE OF swr_cont WITH DEFAULT KEY,
    ls_key            TYPE /iwbep/s_mgw_name_value_pair,
    ls_release_chk    TYPE lty_release_chk.

  DATA:
    ls_header     TYPE bapimepoheader,
    ls_headerx    TYPE bapimepoheaderx,
    lt_return     TYPE STANDARD TABLE OF bapiret2 WITH DEFAULT KEY,
    lv_has_change TYPE abap_bool VALUE abap_false.

  DATA:
    lo_msg TYPE REF TO /iwbep/if_message_container.

  FIELD-SYMBOLS:
    <lfs_return>    TYPE bapiret2,
    <lfs_hist_wi>   TYPE lty_wi_chk,
    <lfs_container> TYPE swr_cont.

  lo_msg = me->/iwbep/if_mgw_conv_srv_runtime~get_message_container( ).

*---------------------------------------------------------------------*
* 1. GET PO FROM URL KEY
*---------------------------------------------------------------------*
  READ TABLE it_key_tab INTO ls_key
    WITH KEY name = 'PoNumber'.

  IF sy-subrc = 0.
    lv_input_po = ls_key-value.
  ENDIF.

  IF lv_input_po IS INITIAL.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PoNumber is required'(020)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

  CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
    EXPORTING
      input  = lv_input_po
    IMPORTING
      output = lv_input_po.

*---------------------------------------------------------------------*
* 2. CHECK PO EXISTS
*---------------------------------------------------------------------*
  CLEAR lv_exists.
  SELECT SINGLE @abap_true
    FROM ekko
    WHERE ebeln = @lv_input_po
    INTO @lv_exists.

  IF lv_exists <> abap_true.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'PO does not exist. Use POST /TaskSet to create it first.'(003)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* 2b. BLOCK UPDATE IF PO IS APPROVED / REJECTED (FINALIZED)
*---------------------------------------------------------------------*
  CLEAR ls_release_chk.
  SELECT SINGLE
    frggr,
    frgrl
    FROM ekko
    WHERE ebeln = @lv_input_po
    INTO CORRESPONDING FIELDS OF @ls_release_chk.

* Active TS* workflow -> PENDING (allow update, still in flow)
  SELECT
    head~wi_id      AS wi_id,
    head~wi_stat    AS wi_stat,
    head~wi_aed     AS done_on
    FROM sww_wi2obj AS obj
    INNER JOIN swwwihead AS head
      ON head~wi_id = obj~wi_id
    WHERE obj~instid       = @lv_input_po
      AND head~wi_rh_task LIKE 'TS%'
      AND ( head~wi_stat = 'READY'
         OR head~wi_stat = 'STARTED'
         OR head~wi_stat = 'SELECTED'
         OR head~wi_stat = 'WAITING' )
    INTO TABLE @lt_active_wi.

  IF lt_active_wi IS NOT INITIAL.
    lv_current_status = 'PENDING'.

  ELSEIF ls_release_chk-frgrl = 'X'.
* Re-release pending after change -> still PENDING
    lv_current_status = 'PENDING'.

  ELSE.
* Read latest DECISION from completed workflow history
    SELECT
      head~wi_id      AS wi_id,
      head~wi_stat    AS wi_stat,
      head~wi_aed     AS done_on
      FROM sww_wi2obj AS obj
      INNER JOIN swwwihead AS head
        ON head~wi_id = obj~wi_id
      WHERE obj~instid       = @lv_input_po
        AND head~wi_rh_task LIKE 'TS%'
        AND head~wi_stat     = 'COMPLETED'
      INTO TABLE @lt_hist_wi.

    IF lt_hist_wi IS NOT INITIAL.
      SORT lt_hist_wi BY wi_id DESCENDING.
      DELETE ADJACENT DUPLICATES FROM lt_hist_wi COMPARING wi_id.
      SORT lt_hist_wi BY done_on DESCENDING wi_id DESCENDING.

      LOOP AT lt_hist_wi ASSIGNING <lfs_hist_wi>.
        CLEAR:
          lt_container,
          lv_decision.

        CALL FUNCTION 'SAP_WAPI_READ_CONTAINER'
          EXPORTING
            workitem_id      = <lfs_hist_wi>-wi_id
          TABLES
            simple_container = lt_container
          EXCEPTIONS
            OTHERS           = 1.

        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.

        LOOP AT lt_container ASSIGNING <lfs_container>.
          IF <lfs_container>-element CP 'DECISION*'.
            lv_decision = <lfs_container>-value.
            EXIT.
          ENDIF.
        ENDLOOP.

        IF lv_decision IS NOT INITIAL.
          EXIT.
        ENDIF.
      ENDLOOP.
    ENDIF.

* Normalize + map decision to clean status
    lv_decision_norm = lv_decision.
    TRANSLATE lv_decision_norm TO UPPER CASE.
    CONDENSE lv_decision_norm.

    IF lv_decision_norm = 'RELEASED'
       OR lv_decision_norm = 'APPROVED'
       OR lv_decision_norm = 'APPROVE'.
      lv_current_status = 'APPROVED'.

    ELSEIF lv_decision_norm = 'REJECTED'
        OR lv_decision_norm = 'REJECT'
        OR lv_decision_norm = 'NOT_RELEASED'.
      lv_current_status = 'REJECTED'.

    ELSE.
      IF ls_release_chk-frggr IS INITIAL.
        lv_current_status = 'APPROVED'.
      ELSE.
        lv_current_status = 'PENDING'.
      ENDIF.
    ENDIF.
  ENDIF.

* Block update if PO is finalized
  IF lv_current_status = 'APPROVED'
     OR lv_current_status = 'REJECTED'.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = |{ 'Cannot update PO. Current status:'(022) } { lv_current_status }|
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* 3. READ INCOMING DATA
*---------------------------------------------------------------------*
  CLEAR ls_task.
  io_data_provider->read_entry_data(
    IMPORTING
      es_data = ls_task
  ).

*---------------------------------------------------------------------*
* 4. BUILD HEADER PATCH
*---------------------------------------------------------------------*
  CLEAR:
    ls_header,
    ls_headerx,
    lt_return.

  IF ls_task-comp_code IS NOT INITIAL.
    ls_header-comp_code  = ls_task-comp_code.
    ls_headerx-comp_code = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF ls_task-doc_type IS NOT INITIAL.
    ls_header-doc_type  = ls_task-doc_type.
    ls_headerx-doc_type = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF ls_task-vendor IS NOT INITIAL.
    lv_vendor = ls_task-vendor.

    CALL FUNCTION 'CONVERSION_EXIT_ALPHA_INPUT'
      EXPORTING
        input  = lv_vendor
      IMPORTING
        output = lv_vendor.

    ls_header-vendor  = lv_vendor.
    ls_headerx-vendor = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF ls_task-purch_org IS NOT INITIAL.
    ls_header-purch_org  = ls_task-purch_org.
    ls_headerx-purch_org = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF ls_task-pur_group IS NOT INITIAL.
    ls_header-pur_group  = ls_task-pur_group.
    ls_headerx-pur_group = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF ls_task-currency IS NOT INITIAL.
    ls_header-currency  = ls_task-currency.
    ls_headerx-currency = 'X'.
    lv_has_change = abap_true.
  ENDIF.

  IF lv_has_change = abap_false.
    lo_msg->add_message_text_only(
      iv_msg_type = 'E'
      iv_msg_text = 'No header update data provided'(004)
    ).

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* 5. CALL BAPI
*---------------------------------------------------------------------*
  CALL FUNCTION 'BAPI_PO_CHANGE'
    EXPORTING
      purchaseorder = lv_input_po
      poheader      = ls_header
      poheaderx     = ls_headerx
    TABLES
      return        = lt_return.

*---------------------------------------------------------------------*
* 6. COLLECT MESSAGES
*---------------------------------------------------------------------*
  LOOP AT lt_return ASSIGNING <lfs_return>.
    IF <lfs_return>-message IS NOT INITIAL.

      IF <lfs_return>-type IS INITIAL.
        lv_msg_type = 'I'.
      ELSE.
        lv_msg_type = <lfs_return>-type.
      ENDIF.

      lo_msg->add_message_text_only(
        iv_msg_type = lv_msg_type
        iv_msg_text = <lfs_return>-message
      ).
    ENDIF.
  ENDLOOP.

  IF line_exists( lt_return[ type = 'E' ] )
     OR line_exists( lt_return[ type = 'A' ] )
     OR line_exists( lt_return[ type = 'X' ] ).

    CALL FUNCTION 'BAPI_TRANSACTION_ROLLBACK'.

    RAISE EXCEPTION TYPE /iwbep/cx_mgw_busi_exception
      EXPORTING
        message_container = lo_msg.
  ENDIF.

*---------------------------------------------------------------------*
* 7. COMMIT
*---------------------------------------------------------------------*
  CALL FUNCTION 'BAPI_TRANSACTION_COMMIT'
    EXPORTING
      wait = 'X'.

*---------------------------------------------------------------------*
* 8. BUILD RESPONSE
*---------------------------------------------------------------------*
  CLEAR ls_response.

  SELECT
    FROM ekko AS a
    LEFT OUTER JOIN zpo_email_map AS b
      ON b~po_number = a~ebeln
    FIELDS
      a~ebeln           AS po_number,
      a~bukrs           AS comp_code,
      a~bsart           AS doc_type,
      a~lifnr           AS vendor,
      a~ekorg           AS purch_org,
      a~ekgrp           AS pur_group,
      a~waers           AS currency,
      b~requester_email AS requester_email
    WHERE a~ebeln = @lv_input_po
    INTO CORRESPONDING FIELDS OF @ls_response
    UP TO 1 ROWS.
  ENDSELECT.

  IF ls_response-requester_email IS NOT INITIAL.
    TRANSLATE ls_response-requester_email TO LOWER CASE.
  ENDIF.

  er_entity = ls_response.

ENDMETHOD.
ENDCLASS.
