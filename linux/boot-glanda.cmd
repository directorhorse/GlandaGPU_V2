setenv bootargs 'console=ttyPS0,115200n8 earlycon clk_ignore_unused'
bootm 0x02000000 0x08000000 0x01f00000
