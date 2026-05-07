class ZCL_Z_TASK_API_MPC_EXT definition
  public
  inheriting from ZCL_Z_TASK_API_MPC
  create public .

public section.

  methods DEFINE
    redefinition .
protected section.
private section.
ENDCLASS.



CLASS ZCL_Z_TASK_API_MPC_EXT IMPLEMENTATION.


METHOD define.

  super->define( ).

  DATA: lo_entity   TYPE REF TO /iwbep/if_mgw_odata_entity_typ,
        lo_property TYPE REF TO /iwbep/if_mgw_odata_property.

  " Get entity Task
  lo_entity = model->get_entity_type( 'Task' ).

  " Bind structure
  lo_entity->bind_structure(
    iv_structure_name = 'ZSTR_TASK'
  ).


ENDMETHOD.
ENDCLASS.
