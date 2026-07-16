function degrees = ccm_frf_diag_wrap_degrees(degrees)
%CCM_FRF_DIAG_WRAP_DEGREES Wrap angles to [-180, 180) degrees.

degrees = mod(degrees + 180, 360) - 180;
end
