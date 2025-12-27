;====================================================================
; PROJE: Home Automation - Board 2 (GOLD MASTER)
; KAPSAM: 
;   1. RA0 -> LDR (Gece Modu Kontrolü)
;   2. RA1 -> SICAKLIK (Simulasyon)
;   3. RA2 -> PERDE KONTROL (Manuel)
;   4. LCD & STEP MOTOR AKTIF
;====================================================================

    LIST P=16F877A
    INCLUDE "P16F877A.INC"

    __CONFIG _FOSC_HS & _WDTE_OFF & _PWRTE_ON & _BOREN_OFF & _LVP_OFF & _CPD_OFF & _WRT_OFF & _CP_OFF

;====================================================================
; DE???KENLER
;====================================================================
    CBLOCK 0x20
        CNT1, CNT2, CNT3    ; Gecikme sayaçlar?
        
        PERDE_HEDEF         ; Gitmek istenen %
        PERDE_MEVCUT        ; O anki %
        ISIK_SEVIYESI       ; LDR De?eri
        SICAKLIK_VAL        ; S?cakl?k De?eri
        
        STEP_INDEX          ; Motor Ad?m?
        
        LCD_TEMP            ; Ekrana yazd?rma de?i?kenleri
        BCD_H, BCD_T, BCD_O
        
        ADC_TEMP            ; Geçici ADC saklay?c?
    ENDC

;====================================================================
; PIN AYARLARI
;====================================================================
#DEFINE LCD_PORT PORTD   ; LCD Data D0-D7
#DEFINE RS PORTE, 0      ; LCD RS
#DEFINE EN PORTE, 1      ; LCD EN

    ORG 0x00
    GOTO MAIN

MAIN
    ; --- 1. PORT AYARLARI ---
    BANKSEL ADCON1
    ; Sola Dayal? (ADFM=0), AN0-AN4 Analog (PCFG=0010)
    MOVLW   b'00000010'
    MOVWF   ADCON1
    
    BANKSEL TRISA
    MOVLW   0xFF        ; PORTA Giri? (Sensörler)
    MOVWF   TRISA
    
    BANKSEL TRISB
    CLRF    TRISB       ; Motor Ç?k??
    CLRF    TRISD       ; LCD Data Ç?k??
    CLRF    TRISE       ; LCD Kontrol Ç?k??
    
    BANKSEL PORTA
    CLRF    PORTB
    CLRF    PORTD
    CLRF    PORTE

    ; --- 2. DE???KENLER? SIFIRLA ---
    CLRF    PERDE_MEVCUT
    CLRF    STEP_INDEX
    MOVLW   d'25'       ; Varsay?lan s?cakl?k 25C ba?las?n
    MOVWF   SICAKLIK_VAL

    ; --- 3. LCD AÇILI? ---
    CALL    LCD_INIT
    CALL    LCD_SABITLER

;====================================================================
; ANA DÖNGÜ
;====================================================================
LOOP
    ; -------------------------------------------------------
    ; ADIM 1: SICAKLIK OKUMA (RA1 / AN1) -- YEN? EKLEND?!
    ; -------------------------------------------------------
    MOVLW   b'10001001'     ; AN1 (Kanal 1) Seç, ADC Aç?k
    MOVWF   ADCON0
    CALL    ADC_WAIT
    
    ; Okunan de?eri (0-255) s?cakl??a (0-50C) dönü?tür
    ; Formül: De?er / 5
    MOVF    ADRESH, W
    MOVWF   ADC_TEMP
    
    ; Basit bölme i?lemi yerine yakla??k sa?a kayd?rma
    BCF     STATUS, C
    RRF     ADC_TEMP, F     ; 2'ye böl
    BCF     STATUS, C
    RRF     ADC_TEMP, F     ; Tekrar 2'ye böl (Toplam 4'e bölündü)
    
    MOVF    ADC_TEMP, W
    MOVWF   SICAKLIK_VAL    ; S?cakl??? kaydet

    ; -------------------------------------------------------
    ; ADIM 2: LDR OKUMA (RA0 / AN0)
    ; -------------------------------------------------------
    MOVLW   b'10000001'     ; AN0 (Kanal 0) Seç
    MOVWF   ADCON0
    CALL    ADC_WAIT
    MOVF    ADRESH, W
    MOVWF   ISIK_SEVIYESI

    ; --- OTOMAT?K KAPATMA MANTI?I ---
    ; E?er I??k < 60 ise (Karanl?k) -> ZORLA KAPAT
    MOVLW   d'60'
    SUBWF   ISIK_SEVIYESI, W
    BTFSS   STATUS, C       ; C=0 ise (Negatif sonuç, I??k < 60)
    GOTO    MOD_GECE        ; Gece Moduna git

    ; -------------------------------------------------------
    ; ADIM 3: PERDE KONTROL (RA2 / AN2) - GÜNDÜZ MODU
    ; -------------------------------------------------------
    MOVLW   b'10010001'     ; AN2 (Kanal 2) Seç
    MOVWF   ADCON0
    CALL    ADC_WAIT
    
    ; Pot de?erini %'ye çevir ( / 2.5 )
    MOVF    ADRESH, W
    MOVWF   PERDE_HEDEF
    BCF     STATUS, C
    RRF     PERDE_HEDEF, F  ; 2'ye böl
    
    ; %100 S?n?rla
    MOVLW   d'100'
    SUBWF   PERDE_HEDEF, W
    BTFSC   STATUS, C
    GOTO    FIX_MAX
    GOTO    MOTOR_ISLEM

FIX_MAX
    MOVLW   d'100'
    MOVWF   PERDE_HEDEF
    GOTO    MOTOR_ISLEM

MOD_GECE
    MOVLW   d'100'          ; Gece ise Hedef %100
    MOVWF   PERDE_HEDEF

MOTOR_ISLEM
    ; -------------------------------------------------------
    ; ADIM 4: MOTOR HAREKET?
    ; -------------------------------------------------------
    MOVF    PERDE_HEDEF, W
    SUBWF   PERDE_MEVCUT, W
    BTFSC   STATUS, Z       ; E?itse dur
    GOTO    EKRAN_GUNCELLE

    BTFSS   STATUS, C       ; Mevcut < Hedef
    GOTO    GIT_KAPAT
    GOTO    GIT_AC

GIT_KAPAT
    CALL    STEP_FWD
    INCF    PERDE_MEVCUT, F
    GOTO    EKRAN_GUNCELLE

GIT_AC
    CALL    STEP_BACK
    DECF    PERDE_MEVCUT, F
    GOTO    EKRAN_GUNCELLE

    ; -------------------------------------------------------
    ; ADIM 5: EKRAN GÜNCELLEME
    ; -------------------------------------------------------
EKRAN_GUNCELLE
    ; --- SICAKLIK GÜNCELLE (Sat?r 1) ---
    MOVLW   0x82            ; T:'den sonraki konuma git
    CALL    LCD_CMD
    MOVF    SICAKLIK_VAL, W
    CALL    PRINT_2DIGIT    ; S?cakl??? yaz

    ; --- LDR GÜNCELLE (Sat?r 2 Ba?) ---
    MOVLW   0xC2            ; L:'den sonraki konum
    CALL    LCD_CMD
    MOVF    ISIK_SEVIYESI, W
    CALL    PRINT_3DIGIT

    ; --- PERDE GÜNCELLE (Sat?r 2 Son) ---
    MOVLW   0xCB            ; C:'den sonraki konum
    CALL    LCD_CMD
    MOVF    PERDE_MEVCUT, W
    CALL    PRINT_3DIGIT

    GOTO    LOOP

;====================================================================
; ALT PROGRAMLAR
;====================================================================
ADC_WAIT
    MOVLW   d'2'            ; Kondansatör dolumu için bekle
    CALL    DELAY_MS
    BSF     ADCON0, GO      ; Çevrimi ba?lat
WAIT_DONE
    BTFSC   ADCON0, GO      ; Bitmesini bekle
    GOTO    WAIT_DONE
    RETURN

; --- Motor ---
STEP_FWD
    INCF    STEP_INDEX, F
    MOVLW   0x03
    ANDWF   STEP_INDEX, F
    CALL    MOVE_M
    RETURN

STEP_BACK
    DECF    STEP_INDEX, F
    MOVLW   0x03
    ANDWF   STEP_INDEX, F
    CALL    MOVE_M
    RETURN

MOVE_M
    MOVF    STEP_INDEX, W
    CALL    GET_STEP
    MOVWF   PORTB
    MOVLW   d'10'           ; Motor H?z?
    CALL    DELAY_MS
    RETURN

GET_STEP
    ADDWF   PCL, F
    RETLW   b'00000001'
    RETLW   b'00000010'
    RETLW   b'00000100'
    RETLW   b'00001000'

; --- LCD ---
LCD_INIT
    MOVLW   d'100'
    CALL    DELAY_MS
    MOVLW   0x38
    CALL    LCD_CMD
    MOVLW   0x0C
    CALL    LCD_CMD
    MOVLW   0x01
    CALL    LCD_CMD
    MOVLW   0x06
    CALL    LCD_CMD
    RETURN

LCD_SABITLER
    ; "T:xxC P:1013"
    MOVLW   0x80
    CALL    LCD_CMD
    MOVLW   'T'
    CALL    LCD_DATA
    MOVLW   ':'
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   'C'
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   'P'
    CALL    LCD_DATA
    MOVLW   ':'
    CALL    LCD_DATA
    MOVLW   '1'
    CALL    LCD_DATA
    MOVLW   '0'
    CALL    LCD_DATA
    MOVLW   '1'
    CALL    LCD_DATA
    MOVLW   '3'
    CALL    LCD_DATA
    
    ; "L:xxx C:xxx%"
    MOVLW   0xC0
    CALL    LCD_CMD
    MOVLW   'L'
    CALL    LCD_DATA
    MOVLW   ':'
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   ' '
    CALL    LCD_DATA
    MOVLW   'C'
    CALL    LCD_DATA
    MOVLW   ':'
    CALL    LCD_DATA
    RETURN

LCD_CMD
    MOVWF   LCD_PORT
    BCF     RS
    BSF     EN
    NOP
    BCF     EN
    MOVLW   d'2'
    CALL    DELAY_MS
    RETURN

LCD_DATA
    MOVWF   LCD_PORT
    BSF     RS
    BSF     EN
    NOP
    BCF     EN
    MOVLW   d'1'
    CALL    DELAY_MS
    RETURN

PRINT_3DIGIT
    MOVWF   LCD_TEMP
    CLRF    BCD_H
    CLRF    BCD_T
    CLRF    BCD_O
H_L MOVLW   d'100'
    SUBWF   LCD_TEMP, W
    BTFSS   STATUS, C
    GOTO    T_L
    MOVWF   LCD_TEMP
    INCF    BCD_H, F
    GOTO    H_L
T_L MOVLW   d'10'
    SUBWF   LCD_TEMP, W
    BTFSS   STATUS, C
    GOTO    O_L
    MOVWF   LCD_TEMP
    INCF    BCD_T, F
    GOTO    T_L
O_L MOVF    LCD_TEMP, W
    MOVWF   BCD_O
    
    MOVF    BCD_H, W
    ADDLW   '0'
    CALL    LCD_DATA
    MOVF    BCD_T, W
    ADDLW   '0'
    CALL    LCD_DATA
    MOVF    BCD_O, W
    ADDLW   '0'
    CALL    LCD_DATA
    RETURN

PRINT_2DIGIT
    MOVWF   LCD_TEMP
    CLRF    BCD_T
T_L2 MOVLW  d'10'
    SUBWF   LCD_TEMP, W
    BTFSS   STATUS, C
    GOTO    O_L2
    MOVWF   LCD_TEMP
    INCF    BCD_T, F
    GOTO    T_L2
O_L2
    MOVF    BCD_T, W
    ADDLW   '0'
    CALL    LCD_DATA
    MOVF    LCD_TEMP, W
    ADDLW   '0'
    CALL    LCD_DATA
    RETURN

DELAY_MS
    MOVWF   CNT3
DL1 MOVLW   d'250'
    MOVWF   CNT1
DL2 NOP
    DECFSZ  CNT1, F
    GOTO    DL2
    DECFSZ  CNT3, F
    GOTO    DL1
    RETURN

    END


