// SPDX-License-Identifier: GPL-2.0-only
// The IEEE-488 bus type of rtl/ieee_drive/types.sv, which this build does not list: Quartus Prime Pro compiles each
// file alone, so a type at file level reaches no other file. Same fields and order; logic, because a net cannot be bit.
package pet_types_pkg;

typedef struct packed {
	logic       atn;
	logic       eoi;
	logic       srq;
	logic       ren;
	logic       ifc;
	logic       dav;
	logic       ndac;
	logic       nrfd;

	logic [7:0] data;
} st_ieee_bus;

endpackage
