# we need to change the pins depending in the side!
#SIDE = "L"
#SDA_PIN = 5 # accidentally short wired those pins on R 
#SCL_PIN = 6 # accidentally short wired those pins on R

# on self soldered boards use 4,3 as well
#SDA_PIN = 4
#SCL_PIN = 3

# LEFT boot: X forward, Y down, Z out
#AXIS_TRANSPOSE = (0, 2, 1)
#AXIS_SIGN      = (0, 0, 1)

# -----------------------------------------------------------------

SIDE = "R"
SDA_PIN = 4
SCL_PIN = 3

# RIGHT boot: X back, Y down, Z out
AXIS_TRANSPOSE = (0, 2, 1)
AXIS_SIGN      = (1, 1, 1)


