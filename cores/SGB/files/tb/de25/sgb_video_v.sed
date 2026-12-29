# video.v for Verilator only: two tri-stated outputs onto scalar nets (it takes no array element there)
/^sprites sprites *(/i wire [7:0] spr_extra_t0, spr_extra_t1; assign spr_extra_tile[0] = spr_extra_t0; assign spr_extra_tile[1] = spr_extra_t1;
s/( spr_extra_tile\[\([01]\)\] )/( spr_extra_t\1 )/
