# ======== Create Project ======== 
create_project -force wizprj hdlverifier_wizard_project


# ======== Add source files to project ========
set SRC1 {C:/Users/zengruize/Documents/design/work/design_i6a/rtl}
set SRC2 {C:/Users/zengruize/Documents/design/work/design_i6a/verification/ton_code_only_vivado_cosim_i6a/rtl}
add_file "$SRC2/LTC2299_read.v"
add_file "$SRC2/dcot_adc_cdc_bridge.v"
add_file "$SRC2/dcot_3adc_cosim_wrapper.v"
add_file "$SRC1/dcot_state_5cycle.v"
add_file "$SRC1/dcot_average_current_4phase.v"
add_file "$SRC2/dcot_control_4phase_pi.v"
add_file "$SRC1/dcot_pulse_gen.v"
add_file "$SRC1/dcot_ton_gen.v"
add_file "$SRC1/dcot_pwm_latch.v"
add_file "$SRC2/dcot_4phase_top_pi_fixed_ref.v"
add_file "$SRC2/dcot_4phase_adc_fixed_ref_cosim_wrapper.v"


# ======== Elaboration options ========
set_property -name {xelab.snapshot} -value {mwcosim_query} -objects [get_filesets sim_1]

# ======== Compile and Elaborate ========
# Compile, elaborate, and start a sim image in order to auto determine
# the top module and its interface information.
set_property source_mgmt_mode All [current_project]
set_property SOURCE_SET sources_1 [get_filesets sim_1]
update_compile_order -fileset sim_1
launch_simulation

# ======== Gather Design Info ========
# DO NOT EDIT.  Needed for gathering top-level design information.
set TOP_MODULE [get_property top [get_fileset sim_1]]
set INPORT_NAMES [get_objects -filter { type == in_port }]
set OUTPORT_NAMES [get_objects -filter { type == out_port }]
report_scope [current_scope] > hdlverifier_tcl_query_info.txt
foreach {port} [concat $INPORT_NAMES $OUTPORT_NAMES] { report_object $port >> hdlverifier_tcl_query_info.txt}

