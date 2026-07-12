# Create design library
vlib work
# Create and open project
project new . compile_project
project open compile_project
# Add source files to project
set SRC1 "C:/Users/zengruize/Documents/design/rtl"
project addfile "$SRC1/dcot_state_5cycle.v"
project addfile "$SRC1/dcot_average_current_4phase.v"
project addfile "$SRC1/dcot_control_4phase.v"
project addfile "$SRC1/dcot_pulse_gen.v"
project addfile "$SRC1/dcot_ton_gen.v"
project addfile "$SRC1/dcot_pwm_latch.v"
project addfile "$SRC1/dcot_4phase_top.v"
project addfile "$SRC1/dcot_4phase_cosim_wrapper.v"
# Calculate compilation order
project calculateorder
set compcmd [project compileall -n]
# Close project
project close
# Compile all files and report error
if [catch {eval $compcmd}] {
    exit -code 1
}
