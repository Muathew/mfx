module aud_distortion(
    input logic clk,
    input logic nreset,

    // I2S Rx AXIs
    input logic [31:0] axis_rx_tdata,
    input logic axis_rx_tvalid,
    output logic axis_rx_tready,

    // I2S Tx AXIs
    output logic [31:0] axis_tx_tdata,
    output logic axis_tx_tvalid,
    input logic axis_tx_tready
);

    logic [23:0] raw_audio;
    logic [23:0] processed_audio;
    
    logic [3:0] meta_data;
    logic [3:0] preamble;

    localparam threshold = 24'sb001000000000000000000000;

    // IP signal decomposition
    assign meta_data = axis_rx_tdata[31:28];
    assign raw_audio = axis_rx_tdata[27:4];
    assign preamble = axis_rx_tdata[3:0];

    always_comb begin
        if (raw_audio > threshold)
            processed_audio = threshold;
        else if (raw_audio < -threshold)
            processed_audio = -threshold;
        else
            processed_audio = raw_audio; 
    end

    always_ff @(posedge clk or negedge nreset) begin
        if (!nreset) begin
            axis_tx_tdata <= '0;
            axis_tx_tvalid <= 1'b0;
        end else if(axis_rx_tvalid && axis_rx_tready) begin 
            axis_tx_tdata <= {meta_data, processed_audio, preamble};
            axis_tx_tvalid <= 1'b1;
        end else if(axis_tx_tready)
            axis_tx_tvalid <= 1'b0; //downstream took the sample, nothing new arrived
    end

endmodule