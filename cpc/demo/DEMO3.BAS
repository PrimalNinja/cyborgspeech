10 ' CPC SPEECH 3: the voice made as it speaks
20 MODE 1:PRINT "CPC Speech 3":PRINT
30 a$="Hello. I am your Amstrad. I can say anything you type, even words I have never seen before.":PRINT a$:|CY,@a$
40 |PITCH,140:a$="And I can speak higher.":PRINT a$:|CY,@a$
50 |PITCH,80:a$="Or lower.":PRINT a$:|CY,@a$
60 |PITCH,0
70 PRINT:PRINT "Type something to say (nothing ends):"
80 LINE INPUT "> ",a$:IF a$="" THEN END
90 |CY,@a$:GOTO 80
