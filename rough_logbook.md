# 1/11/26 & 2/11/26
Iterated through designs on an notepad to answer these questions (answers given in italics):
- what inputs are required to for configuration and letter coding

*inputs are letter (5bits 26 letters); rotor selection (3bits per rotor choose 3 out of 5) initial position (5bits per rotor); plugboard (10bits per connection using up to 10 letter links).*
*As for the regular input, each letter would need 5bits (to encode 26 letters) looking at these numbers, it seems that a 32bit input would be ideal*

*Input Configuration: first 32b:3+3+3+5+5+5+6+1+1 as Rotors 1,2&3 + Rotor Position 1,2&3, 6b empty + config bit + concatenate bit
second 32b:5+5+5+5+5+5+1+1 as Notch position: 1,2&3 + plugboard letter 1&2 + 5 empty + config bit + concatenate bit
nth 32b:5+5+5+5+5+5+1+1 as plugboard letter 1&2 + plugboard letter 1&2, plugboard letter 1&2 + config + concatenate bit*

- what elements make up the enigma machine?
  
*consists of the following state machine: input letter -> plugboard -> Rotor 1->2->3 -> reflector -> reverse rotor order 3->2->1 -> plugboard -> output*

  - and what elements can I include in my first iteration?
    
*I can include the rotors to encode the letter with only the rotor selection configuration option. Then check how much space this would take up and continue working on expanding it.*

# 6/11/26
I created a testbench to test the code I have written, to make sure that all the code is running properly. Testing out the rotors and the rotor configuration, checking the output and the individual flops that store the data. 
Synthesised the design using LibreLane, and ran into some problems with this. Need to look at this further.

# 11/11/26
I fixed the issue, as it need some initialised values for some of the wires. After synthesis, I checked the area utilisation which was around 0.4. I did notice errors regarding slew, which doesn't seem to interferer with the programming and will fix this in the future.

I implemented the reflector as a LUT and implemented this into the design, like the other rotors. For the rotor inverse, I coded in more LUTs as it makes visualising and coding easier, but will need to change this in the future to optimise for area. I updated the testbench to check that the rotors are moving through the system correctly and match the expected outputs.

I spent a long time trying te design and and implement a system that increments the rotor by 1 after every key press, like the real enigma machine. As these are all using LUTs, I need to index the LUTs differently and include an offset with my binary encoded letter. I found that the equation (given below) allow this to work using the existing LUT method. I implemented this but am yet to check it.
$$Index_{fwd}=(input+pos)$$
$$Index_{inv}=(LUT(Index_{fwd})-pos)$$

# 14/11/26
Implemented the equation from before, and updated the testbench to test that it worked. It worked in simulation. I fixed some other small bugs that I missed last time, with typos in the binary.

I added a separate add and subtract function that rolls over back to 25, implemented the notch position rotating the second rotor and third rotor when needed, accounting for the double shift. Created a check to make sure the input is not over 26 as this would not work in the LUT.

There is a space limitation now, which stops me synthesising the design. Optimisations need to be made to the tables to allow for placement. My first idea is to somehow reuse the LUTs for the inverse.

Another error crept up when I tried to upload the design to github. The inputs ui_in and uio_in are both restricted to being 8 bits long, I will have to find a way to reduce this length.

# 15/11/26
I fixed the issue with the input being too long. I created a register that loads values into it over 3 clock cycles to write the configuration 3 times (total 24 bits: 15 bits for initial rotor position and 9 bits for rotor selection).

The next optimisation was to reduce redundancy by removing the extra LUTs, the method I used to implement this is by iterating over the existing LUTs to look for the target letter and store the input. However, this implementation caused the system to expand even further from 103% to 127%. 

# 16/11/26

I have fixed the overutilisation issue with my design. After reading more about how functions work, I understood that the LUTs were rebuilt every time the function was called as I was not waiting for a clock signal. This also explains why when I removed the reverse LUTs and replaced it with a module that goes through each element in the LUT, it increased the area. To fix this, I implemented a clocked sequence that steps through each rotor using a clock which also allows for better clock distribution with a lower critical path time.

This implementation was followed by an update to the testbench to allow for accurate checking with the new output clock timings. This now only uses 59% of the area as a significant improvement of 48%.

# 23/11/26
I am reworking the code to fix bugs and make it easier to read/edit. I have made a new header file .vh to store all the LUTs which will be used, but won't need to be changed as they are constant. I have fixed the issue of the stages starting on 1 rather 0. I have fixed the issue of the input being read multiple times and have implemented a read once block that checks parameters:
-> `wire go = trig & ena & config_loaded & (state == IDLE);` this checks for (strobe rising edge, if its enabled, if config bytes are loaded, if its not currently encrypting)
This helps prevent encryption before config is loaded, new characters being accepted before old ones are in progress, 

The 2 states are IDLE and ROT where the state machine is either in IDLE where the values are stored in result or before any encryption, or with ROT where the values are being propagated through the rotors where the values are being encrypted through rotor1->rotor2->rotor3->reflector->inv_rotor3->inv_rotor2->inv_rotor1. 

Both these changes reduced some redundancy and reduced my overall utilisation down to 54.7%.

Expanded the testbench to run standardised tests for the enigma machine with different rotor initial conditions and rotor configurations. Inputting A and seeing the change in the letter and comparing this to the expected values. Testing values between rotor and final values. I also tested edge cases where the numbers roll over from A->Z or vice versa through modulo addition and subtraction, and testing the double notch step where the notch of rotor 1 and 2 are trigged making the rotor rotate twice.

# 26/11/26
I fixed the github issue, by instantiating the pins through the info.yaml file and the github process runs successfully.
Replaced rotor table to have forward and reverse in one case which creates less tables in the design. had to revert as this increased the slew errors and only reduced the utilisation by 1%

To try and reduce the slew error, I am separating the rotor function into 2 sections, phase 1 is the address phase and look up phase, this should help with the clock timings as there are more buffered values. Tried multiple iterations of configuration with different buffers and settings, which ran me over the compute limit for the week. Will spend more time making the testbench check more thoroughly.

I reintroduced the plugboard design which acts in the following order Letter -> plugboard swap -> Rotor 1 -> 2 -> 3 -> Reflector -> Inverse Rotor 3 -> 2 -> 1 -> plugboard swap -> output. As my space allows for addition implementations, I have opted to try the design with just 2 plugs to gauge the utilisation before proceeding with implementing the rest of the 10 pairs.

# 27/11/26
I migrated to using iverilog and github.

I created points that I wanted checked in the testbench and rewrote the entire testbench to check based on the parameters mentioned in the testbench.

As I am not able to check every configuration and input as this is simply too long, I will divide checking into blocks. To check the LUTS are correct I can implement this check $$R^{-1}(R(x)) = x$$ and similarly with the plugboard values $$P(P(x))= x$$. 

After implementing the plugboard, the utilisation went to around 61% which shows that implementing the plugboard is possible in this space. I have expanded on the design to include all of the plugboard design, which includes the 10 pairs of letters. This means that we need to have 20 bytes of config as we need 5 bits per letter and each input word can only store 8 bits.

# 28/11/26
After trying to synthesise the design using LiberLane on github, the utilisation has increased to 144.1% which caused it to fail. 
- There are 2 copies, plug_in and plug_out so has 20 comparisons and 20 range checks twice.
- Massive register to store plugs (100 bits)
So to fix this, I will have only one plugboard instance.
Optimised plugboard logic through XOR comparison with the help of AI, so I don't use a N to 1 mux which uses a lot of area. 

# 29/11/26
Added a flag that checks for errors in configuration and toggles a valid bit at the output to inform user about incorrect inputs. So now has a validation for the letter and for the rotors.

After synthesising the area is now currently on 95% and the detailed placement failed in LibreLane, so even more space optimisation is required.

Change the rotor_luts.vh case tables to have a don't care value as default rather than the input which saves space as the values can be decide to optimise for space.

With these changes I am very close to getting the placement successful however I am still 0.4% away "Target density 0.9943 exceeds the maximum allowed 0.9900". After increasing the optimisation all the way up to 95 % it doesn't seem to change the error, hence the actually area needs to be optimised through RTL. And increasing the density this high leaves me with no room for CTS buffer placement.

Instead of having a 100bit register, we can use a look up table instead, which is created from the config and any letters that arn't mapped to another letter just map to itself instead. this reduced it to 93% total utilisation, but placement still require more room.

The mod26_add and mod26_sub, are recreated, so it needs to be shared, implementing this into the current design to save on space. 

Fixed yosys error because pending_a wire was being driven by multiple signals. Area is now 101.6% which fails the build again.

Completed slight optmisation on the mudolo arithmetic, made it more flexible for the synthesiser to optmise area. And change forward and inverse lookups to share the same selection structure instead of making both and muxing them.

Even after the optmisiation the space is still over 108%, removing 2 plugs did not solve the issue.

Edit the code to implement multiple flops instead of one massive one, still using 10 plug pairs stays around 110%

# 30/11/26
Implement the design from earlier iteration using only 2 plugboard slots, to see if there were any other changes that increased the area. Area increased because of large plugboard size, reducing it through the old method with multiple registers works and is easier to read than a large register, and long loop to check plug pairs. Increasing to 4 pairs increases the area to 115%. Retry plugboard lookup table approach.

