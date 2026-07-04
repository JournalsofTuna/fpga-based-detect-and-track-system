# fpga-based-detect-and-track-system
Final Year Project Demo

details

FPGA based Red Object Detection and Servo Controller System

it developed by on Vivado

Components:
Basys-3,
OV7670 Camera,
Jumper Cables,
MG996R CR Servo,
5V/3A DC Power,
VGA cable and Monitor.

Architecture details:

streaming pipeline, QVGA 320x240, RGB margin detect, 2D neighbourhood filter and centroid filter -> transformation to PWM


<img width="832" height="695" alt="image" src="https://github.com/user-attachments/assets/86b14995-78da-4c55-8a03-7a59821ba0ed" />

[still have a problem with detect the density of red pixel but it can improvable, i may remind you this is a demo project.]

a look from simulation on vivado:

<img width="1366" height="707" alt="image" src="https://github.com/user-attachments/assets/1d5c2ca7-3f59-4a4d-9da3-3721de2a36ae" />

this simulation output is answer of how can camera find centroid.


sources:
https://www.fpga4student.com/2018/08/basys-3-fpga-ov7670-camera.html for the integrate the camera modules and serial data paths + vibe coding with claude.






