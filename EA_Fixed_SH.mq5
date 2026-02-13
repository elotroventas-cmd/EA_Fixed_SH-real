//+------------------------------------------------------------------+
//|                    VP_MP_V23_PRO.mq5                             |
//| Índices / Energía: AMT + Volume Profile + IB/VA                  |
//| RTH fijo (servidor) + IB/ATR/VA + Breakout/Retest                |
//| Confirmación M1 (opcional), cooldown, time-stop, force-flat RTH  |
//| SL estructural + mínimo por ATR M5, gestión BE/scale/trailing    |
//| Agregadas estrategias: Ruptura Directa IB y Reversión al POC     |
//+------------------------------------------------------------------+
#property strict
#include <Trade/Trade.mqh>
CTrade trade;
//======================== INPUTS SESION / IB =======================
input bool     InpUseFixedServerRTH     = true;
input string   InpFixedRTHStart         = "16:30"; // (HFM=09:30 NY)
input string   InpFixedRTHEnd           = "22:45"; // (HFM=16:00 NY)
input int      InpRTHMarginMin          = 15;
input int      InpLastEntryCutoffMin    = 30;
input int      InpIBMinutes             = 60;
input int      InpNoTradeFirstMinutes   = 2;
input int      InpNoTradeLastMinutes    = 15;
input bool     InpFuturesOnly           = true;
input string   InpIndexWhitelist        = "US500,US100,US30,USOIL,WTI,BRENT";
//======================== RIESGO / EJECUCION =======================
input group "=== PROP FIRM RISK MANAGEMENT ==="
input double   InpRiskPerTrade          = 1.0;    // % riesgo base por operación (cuando cuenta sana)
input double   InpMaxDailyLossPct       = 4.5;    // Máximo drawdown diario permitido (4.5% margen)
input double   InpDailyBreakerPct       = 3.0;    // Límite diario ESTRICTO: 3% = parar hasta mañana
input double   InpMaxTotalDrawdownPct  = 10.0;   // Máximo drawdown total (Hard Stop permanente)
input double   InpRiskTaperingBufferPct = 5.0;   // % buffer seguridad: riesgo se reduce al acercarse al 10% DD
input double   InpMinRiskPct            = 0.1;   // Riesgo mínimo cuando muy cerca del Hard Stop
input bool     InpUsePropFirmMode      = true;   // Activar modo estricto para prop firms

input group "=== DEFENSA EN PROFUNDIDAD ==="
input int      InpLossCooldownMinutes   = 60;    // Minutos de pausa tras Stop Loss (anti revenge trading)
input double   InpDailyProfitTriggerPct  = 2.0;   // Si ganancia del día >= este %, activar protector
input double   InpDailyGivebackFrac     = 0.5;   // Si devuelve esta fracción de ganancias del día, cerrar todo

input group "=== LEGACY RISK CONTROLS ==="
input double   InpMaxMoneyPerTrade      = 0.0;
input int      InpSlippage              = 10;
input double   InpMaxSpreadPoints       = 90;
input double   InpMaxDailyLossMoney     = 100;
input int      InpMaxConsecLosses       = 2;
input int      InpLossCooldownSeconds   = 1800;
input bool     InpHardStopDaily         = true;
input int      InpMaxTradesPerDay       = 2;
input bool     InpAllowHedge            = false;
input bool     InpReenterAfterTP        = false;
input int      InpExitCooldownSeconds   = 0;
//======================== PERFIL / VOLUMEN =========================
input ENUM_TIMEFRAMES InpVPTimeframe    = PERIOD_M5;
input int      InpMaxBins               = 600;
input double   InpVAFraction            = 0.70;
input int      InpExpireNoRetestDays    = 3;
input int      InpKeepVALogDays         = 8;
input int      InpVolEvalMinutes        = 5;
input double   InpVolBreakMult          = 1.20;
input double   InpVolRetestMult         = 1.10;
input double   InpMinBreakPts           = 12.0;
//======================== ESTRATEGIAS ==============================
input bool     InpUseRetestStrat        = true;
input bool     InpUseBreakoutStrat      = true;     // Breakout original (con retest)
// --- NUEVAS ESTRATEGIAS ---
input bool     InpUseIB_DirectBreakout  = true;     // Estrategia 3 (Ruptura Directa IB)
// --- ESTRATEGIA OPEN DRIVE (IMPULSO DE APERTURA) ---
input bool   InpUseOpenDriveStrat      = true;  // Activar Open Drive
input int    InpOpenDrive_Minutes      = 30;    // Analizar primeros 30 min (Barra M30)
input double InpOpenDrive_MinBodyPct   = 0.65;  // El cuerpo debe ser el 65% de la vela (fuerza)
input double InpOpenDrive_VolMult      = 1.2;   // Volumen 20% superior al promedio
input double InpOpenDrive_BreakBuffer  = 3.0;   // Puntos extra para confirmar ruptura

//======================== TREND FILTER (M15) =======================
input bool     InpUseTrendFilter        = true;
input int      InpEMAFastPeriod         = 100;
input int      InpEMASlowPeriod         = 200;
input bool     InpUseSlowEMA            = true;
//======================== SL/TP & SALIDAS ==========================
input bool     InpUseBEat1R             = true;
input double   InpBE_RMultiple          = 1.00;
input double   InpBE_BufferPoints       = 15.0;
input int      InpBE_MinHoldSeconds     = 180;
input bool     InpUseHVNLVNtrail        = true;
input double   InpTrailBufferPoints     = 2.0;
input double   InpHVN_ThresholdMult     = 0.80;
input double   InpLVN_ThresholdMult     = 0.80;
input bool     InpTrailOnlyAfterBE      = true;
input bool     InpUseATRtrailing        = false;
input int      InpATRperiodTrail        = 14;
input double   InpTrail_ATR_Mult        = 1.0;
input double   InpMaxSL_Frac_IBRange    = 0.90;
input double   InpMaxSL_Frac_VAWidth    = 0.70;
input bool     InpRejectIfSLTooWide     = false;
input double   InpMaxSL_AbsolutePts     = 0.0;
input double   InpRR_Balance            = 9.60;
input double   InpRR_Trend              = 2.70;

//======================== SCALE-OUT ================================
input bool     InpUseScaleOut           = true;
input double   InpScale1_R              = 2.0;
input double   InpScale1_Frac           = 3.00;
input double   InpScale2_R              = 3.0;
input bool     InpBEatScale1            = true;
//======================== PENDINGS / COOLDOWN ======================
input bool     InpUseStopOrdersForBreakout = true;
input double   InpStopBufferPoints         = 2.0;
input int      InpPendingCancelMinutes     = 30;
input double   InpMinDistanceBetweenPendingsPts = 8.0;
input int      InpCooldownAfterEntrySec    = 180;
input int      InpMaxMinutesInTrade        = 0;
input bool     InpForceFlatAtSessionEnd    = false;

//======================== CONFIRMACION BREAKOUT ====================
input bool     InpRequireM1CloseForBreakout = true;
input double   InpBreakConfirmPts           = 2.0;

//======================== SL ESTRUCTURA / ATR M5 ===================
input double   InpMinSL_ATR_M5_Mult       = 1.5;
input double   InpStructureBufferPts      = 3.0;

//======================== POC / SUAVES / VISUAL ====================
input double   InpAvoidPOC_RadiusPoints   = 10.0;
input bool     InpGentleForcedEntries     = false;
input int      InpGentleMaxPerDay         = 4;
input double   InpGentleMaxSLPoints       = 120.0;
input bool     InpShowRTH_VolumeProfile   = false;
input int      InpVP_DrawEverySeconds     = 5;
input int      InpVP_MaxWidthSeconds      = 300;
input double   InpVP_BinPoints            = 2.0;
input color    InpVP_Color                = clrDodgerBlue;

//======================== MISC ====================================
input bool     InpDebugMode               = false;
input int      InpMagic                   = 20250919;
input string   InpJournalFile             = "MPVP_Pro_Journal.csv";

//================= SALIDAS POR ESTRATEGIA (OVERRIDES) ===============
input bool InpUseExitOverride_FADE      = true;
input bool InpUseExitOverride_OII       = false;
input bool InpUseExitOverride_GAP_FADE  = false;
input bool InpUseExitOverride_GAP_CONT  = false;
input bool InpUseExitOverride_BO_RET    = false;
input bool InpUseExitOverride_BO_DIR    = false;

input group "=== VOLATILITY TARGETING SQRT ==="
input bool    InpUseVolTargetSqrt   = true;    // Usar fórmula sqrt() para vol
input double InpVolTarget_MinScale   = 0.50;    // Escala mínima (50%)
input double InpVolTarget_MaxScale   = 1.50;    // Escala máxima (150%)

// Asegúrate de tener InpATR_TargetPts definido en algún lado o agrégalo:
input double InpATR_TargetPts        = 40.0;

// ==========================================================================
// [NUEVOS INPUTS: EARLY LOSS & VOLATILITY GUARDS]
// ==========================================================================
input group "=== DD KILL SWITCHES ==="
input double InpEarlyLossBlockPct = 1.2;   // Modificación 1: Stop si pierde 1.2% temprano
input int    InpEarlyLossMinutes  = 120;   // Ventana crítica: primeras 2h
input double InpATRExpansionBlock = 1.8;   // Modificación 3: Bloqueo por explosión de volatilidad
input double InpMaxONRangeATR     = 1.5;   // Modificación 4: Bloqueo por rango Overnight excesivo

// FADE
input bool   InpFADE_useScaleOut=true;
input double InpFADE_scale1R=1.0, InpFADE_scale1Frac=0.5, InpFADE_scale2R=2.0;
input bool   InpFADE_useBE=true, InpFADE_BEatScale1=true;
input double InpFADE_BER=1.0, InpFADE_BEbufPts=2.0; input int InpFADE_BEmin=120;
input bool   InpFADE_useNoGiveback=true; input double InpFADE_giveback=0.38;
input bool   InpFADE_useHVNLVN=true; input double InpFADE_trailBuf=2.0;
input bool   InpFADE_useATR=false; input int InpFADE_ATRp=14; input double InpFADE_ATRm=1.0;
input int    InpFADE_maxMin=60;

// BO_RET (ejemplo; replica para BO_DIR, OII, GAP_FADE, GAP_CONT)
input bool   InpOII_useScaleOut=false;
input double InpOII_scale1R=2.0, InpOII_scale1Frac=3.0, InpOII_scale2R=3.5;
input bool   InpOII_useBE=true, InpOII_BEatScale1=true;
input double InpOII_BER=1.3, InpOII_BEbufPts=2.0; input int InpOII_BEmin=180;
input bool   InpOII_useNoGiveback=true; input double InpOII_giveback=0.48;
input bool   InpOII_useHVNLVN=true; input double InpOII_trailBuf=2.5;
input bool   InpOII_useATR=true; input int InpOII_ATRp=14; input double InpOII_ATRm=1.1;
input int    InpOII_maxMin=240;

// ===== Overnight Inventory Imbalance (OII) =====
input bool   InpUseOvernightInventory     = true;   // OIIStrat
input int    InpOII_WindowMinutes          = 60;
input double InpOII_TouchTolPts            = 2.0;
input double InpOII_MinDriftPts            = 15.0;
input double InpOII_MinRangePts            = 25.0;
input bool   InpOII_RequireM1Rejection     = true;
input bool   InpOII_TargetPrevPOC          = true;

//======================== VP SEMANAL / MENSUAL =====================
input bool   InpUseWeeklyVPTrendFilter   = true;
input bool   InpUseMonthlyVPTrendFilter  = true;
input int    InpWeeklyLookbackWeeks      = 1;    
input int    InpMonthlyLookbackMonths    = 1;    
input bool   InpVPBiasRequireBoth        = false;

//======================== FADE (rechazo VA previo) =================
input bool   InpUseFadeStrat            = true;   // FadeStrat
input bool   InpFade_OnlyRTHWindow      = true;  
input int    InpFade_RTHWindowMinutes   = 60;    
input double InpFade_TouchTolPts        = 2.0;    
input bool   InpFade_RequireM1Rejection = true;  
input double InpFade_StopVolMult        = 1.30;  
input bool   InpFade_UseDelta           = true;  
input int    InpFade_DeltaMinutes       = 1;    

input bool   InpFade_UseStopOrders      = true;  
input double InpFade_EntryBufferPts     = 1.5;  
input double InpFade_StructBufferPts    = 3.0;    

input bool   InpUseNoGiveback   = true;
input double InpGivebackFrac    = 0.45;

// ===== GAP INTEGRATION SHIM (pegar tras los #include) =====

// Inputs GAP
input bool   InpUseGapEngine      = false;   // GapStrat
input bool   InpUseGapFade        = true;  
input bool   InpUseGapCont        = true;
input int    InpGapWindowMinutes  = 20;
input double InpGapATR_FadeMax    = 0.35;  
input double InpGapATR_ContMin    = 0.70;  
input double InpVolOpen_FadeMax   = 1.10;  
input double InpVolOpen_ContMin   = 1.30;
input double InpMicro_ATR_M1_Mult = 0.0;
input double InpCandleMinBodyPts  = 3.0;
input double InpCandleMaxWickPts  = 6.0;

input bool   InpGapSkipMidBand                    = true;  
input double InpGapMidBandLowATR                  = 0.35;  
input double InpGapMidBandHighATR                 = 0.70;  

input bool   InpGapAllowFadeOnlyInsidePrevVA      = true;  
input bool   InpGapRequireOpenOutsideVA_forCont   = true;  

input int    InpGapConfirmBars                    = 3;      
input double InpGapOpenDriveMinBodyPct            = 55.0;  

// --- GAP acceptance filters ---
input int    InpOpenAcceptMinutes   = 3;    
input double InpOpenAcceptTimeFrac  = 0.60;
input int    InpEarlyProfileMinutes = 10;  
input bool   InpUseWeeklyPOC        = true;
input bool   InpTargetUseNearestPOC = true;

// ==== INPUTS NUEVOS ====
input bool   InpUseDynRisk        = true;
input double InpRiskMin           = 0.10;  
input double InpRiskMax           = 0.30;  
input int    InpATRDaysRisk       = 20;

double DynRiskPercent(){
  if(!InpUseDynRisk) return InpRiskPercent;
  int h = iATR(_Symbol, PERIOD_D1, InpATRDaysRisk);
  if(h==INVALID_HANDLE) return InpRiskPercent;
  double b[]; ArraySetAsSeries(b,true);
  if(CopyBuffer(h,0,0,1,b)<=0){ IndicatorRelease(h); return InpRiskPercent; }
  double atrPts = b[0]/_Point; IndicatorRelease(h);
  if(atrPts<=0) return InpRiskPercent;
 
  // Cap de riesgo si PeakDD excedido en modo SoftCap
if(InpUsePeakDDGuard && InpPeakDD_SoftCap && g_peak_lock){
  // fuerza al mínimo configurado
  return InpRiskMin;
}

  // si el ATR actual duplica el objetivo -> bajamos riesgo ~1/sqrt(2)
  double k = MathSqrt(MathMin(MathMax(InpATR_TargetPts/atrPts, 0.25), 4.0));
  double rp = InpRiskPercent * k;
  return MathMax(InpRiskMin, MathMin(InpRiskMax, rp));
}

// ==== INPUT NUEVO ====
input bool   InpUsePeakDDGuard = true;
double g_peak_eq = 0.0;

bool PeakDDGuardOK(){
  if(!InpUsePeakDDGuard) return true;

  double eq = AccountInfoDouble(ACCOUNT_EQUITY);
  if(g_peak_eq<=0.0) { g_peak_eq=eq; g_peak_ts=TimeCurrent(); }

  // actualiza pico si equity sube
  if(eq > g_peak_eq){
    g_peak_eq = eq;
    g_peak_lock = false;
  }

  double ddPct = (g_peak_eq>0.0 ? 100.0*(g_peak_eq-eq)/g_peak_eq : 0.0);

  if(ddPct <= InpMaxPeakDDPct){
    return true; // ok
  }

  // umbral excedido
  if(!g_peak_lock){ g_peak_lock = true; g_peak_lock_time = TimeCurrent(); }

  if(InpPeakDD_SoftCap){
    // no bloquees; deja que DynRisk limite el tamaño
    return true;
  } else {
    // bloqueo duro con rearme por tiempo
    if(InpPeakDD_CooldownDays>0 && (TimeCurrent()-g_peak_lock_time) >= InpPeakDD_CooldownDays*86400){
      g_peak_eq = eq; g_peak_lock=false;
      Journal("PeakDD rearme por cooldown, nuevo pico=" + DoubleToString(g_peak_eq,2));
      return true;
    }
    return false;
  }
}

// ==== INPUTS NUEVOS ====
input bool InpUseWMFilter = true;          // habilitar filtro W/M
input int  InpWM_Mode     = 0;            

input bool InpGateFade_TueThuOnly = false;
// asumimos que ya calculas VPW/VPM y flags VPW_ok/VPM_ok

bool LongTermFilterOK(bool isLong){
  if(!InpUseWMFilter || (!VPW_ok && !VPM_ok)) return true;
  double mid=(SymbolInfoDouble(_Symbol,SYMBOL_BID)+SymbolInfoDouble(_Symbol,SYMBOL_ASK))*0.5;
  int bias=0;
  if(VPW_ok){ if(mid>VPW.VAH) bias++; else if(mid<VPW.VAL) bias--; }
  if(VPM_ok){ if(mid>VPM.VAH) bias++; else if(mid<VPM.VAL) bias--; }
  if(InpWM_Mode==0) return (isLong? bias>=0 : bias<=0);
  if(InpWM_Mode==1) return (isLong? bias>0  : bias<0);      // solo a favor en tendencia
  // modo 2: exige estar del mismo lado de ambos POC
  if(VPW_ok && VPM_ok){
    bool okLong  = (mid>VPW.POC && mid>VPM.POC);
    bool okShort = (mid<VPW.POC && mid<VPM.POC);
    return (isLong? okLong : okShort);
  }
  return true;
}

input bool   InpUseNewsGuard         = true;
input string InpNewsTimesUTC         = "2025.11.07 13:30; 2025.12.11 19:00"; // ej. UTC
input int    InpNewsBlockMinBefore   = 20;
input int    InpNewsBlockMinAfter    = 20;

bool NewsWindowActive()
{
   if(!InpUseNewsGuard || StringLen(InpNewsTimesUTC) == 0)
      return false;

   datetime nowUTC = TimeGMT();

   int pos = 0;
   while(true)
   {
      int semi = StringFind(InpNewsTimesUTC, ";", pos);
      string tok = (semi >= 0 ? StringSubstr(InpNewsTimesUTC, pos, semi - pos)
                              : StringSubstr(InpNewsTimesUTC, pos));
      tok = Trim(tok);

      if(StringLen(tok) > 0)
      {
         datetime t = StringToTime(tok); // UTC
         if(t > 0)
         {
            datetime blockStart = t - (InpNewsBlockMinBefore * 60);
            datetime blockEnd   = t + (InpNewsBlockMinAfter  * 60);
            if(nowUTC >= blockStart && nowUTC <= blockEnd)
               return true;
         }
      }

      if(semi < 0) break;
      pos = semi + 1;
   }

   return false;
}

input bool   InpPeakDD_SoftCap      = true;  // en DD>umbral: NO bloquear; solo capear riesgo
input bool   InpPeakDD_ResetDaily   = true;  // reasignar pico al cambiar de día
input int    InpPeakDD_CooldownDays = 3;     // rearme duro por tiempo (si usas hard-stop)
input double InpMaxPeakDDPct        = 8.0;  // sube umbral (8% era agresivo)

input bool   InpRelaxSpreadAtOpen     = true;   // relajar spread en ventana GAP
input double InpSpreadOpenMultiplier  = 3.0;    // multiplicador de tolerancia en esa ventana

//======================== FILTROS ESTADÍSTICOS (REPORT OPTIMIZATION) =================
input group "=== STATISTICAL FILTERS ==="
input bool   InpStat_LongOnly      = true;  // FORZAR SOLO COMPRAS (El reporte dice que los cortos no pagan)
input bool   InpStat_SkipFridays   = true;  // EVITAR VIERNES (Día perdedor neto)
input bool   InpStat_AvoidDeathZone= true;  // EVITAR 16:00-18:00 (Zona de mayores pérdidas)
input int    InpDeathZoneStartH    = 16;    // Hora inicio zona muerta
input int    InpDeathZoneEndH      = 18;    // Hora fin zona muerta

// ==========================================================================
// [REEMPLAZAR TODO EL BLOQUE DE INPUTS INSTITUCIONALES Y GLOBALES]
// ==========================================================================
input group "=== INSTITUTIONAL ENGINE ==="
input bool   InpUseInstitutionalEngine = true;
input double InpRiskPercent            = 0.5;   
input double InpMaxDailyDD             = 3.0;   

// 1. OFI Memory
input bool   InpUseOFI_Filter          = true;
input double InpOFI_Threshold          = 200.0;
input double InpOFI_Decay              = 0.90;  

// 2. Regime Filters
input int    InpRegimeConfirmCandles   = 3;     
input double InpTrendThresholdATR      = 0.5;   

// 3. Equity Guard
input bool   InpUseEquityTrail         = true;
input double InpEquityTrailPct         = 5.0;   

// 4. Volatility Targeting & Rule 80 (LO QUE FALTABA)
input bool   InpUseVolatilityTargeting = true;  // <--- NUEVO
input bool   InpUseRule80              = true;  // <--- NUEVO (Para Institutional_Rule80)

// ==========================================================================
// [GLOBALES Y ESTRUCTURAS CORREGIDAS]
// ==========================================================================
int    hATR;                  
double g_OFI_Sum = 0;         
double g_MaxEquityToday = 0;  
bool   g_OFI_Available = true;

// Globals para VP Incremental (LO QUE FALTABA PARA ArrayFree/Resize)
double g_VolMap[];         // <--- FALTABA ESTO
double g_VolMapBasePrice;  // <--- FALTABA ESTO

enum ENUM_MARKET_REGIME {
   REGIME_WAITING   = 0, 
   REGIME_TREND_UP  = 1, 
   REGIME_TREND_DN  = 2, 
   REGIME_ROTATION  = 3, 
   REGIME_NEUTRAL   = 4  
};

// ==========================================================================
// [SESSION THESIS ENGINE] - GOBERNANZA DE ESTRATEGIAS (CORREGIDO)
// ==========================================================================
enum ENUM_SESSION_THESIS {
   THESIS_WAITING = 0,             // Esperando datos
   THESIS_TREND_INITIATIVE = 1,    // Tendencia / Discovery
   THESIS_ROTATION_RESPONSIVE = 2, // Rango / Rotación
   THESIS_NEUTRAL_UNCERTAIN = 3    // Incertidumbre / Mercado Sucio
};

ENUM_SESSION_THESIS g_SessionThesis = THESIS_WAITING;

input group "=== THESIS ENGINE ==="
input bool   InpUseThesisEngine     = true;
input double InpThesis_Trend_GapATR = 0.7;
input double InpThesis_Rot_GapATR   = 0.35;
input double InpThesis_MinIB_ATR    = 0.6;

ENUM_MARKET_REGIME g_CurrentRegime = REGIME_WAITING;
bool g_RegimeLocked = false; 

struct StrategyPermissions {
   bool allowLong;
   bool allowShort;
   bool allowBreakout;
   bool allowFade;
   bool allowContinuation;
   double riskScale; 
} g_Perms;

// --- PEGAR EN SECCIÓN INPUTS (Bajo Group "THESIS ENGINE" o similar) ---
input group "=== INSTITUTIONAL FIXES ==="
input int    InpMarketStateMinutes   = 20;   // Solución 2: Espera inicial para confirmar estado
input double InpSessionRiskBudget    = 5.0;  // Solución 5: Riesgo Máximo acumulado por sesión (%)
input double InpLiquiditySweepATR    = 0.8;  // Solución 3: Buffer de Stop para barridos
input double InpRangeExhaustionPct   = 0.90; // Solución 6: Stop trading si Rango > 90% ATR

// --- PEGAR EN SECCIÓN GLOBALES (Junto a DS, etc) ---
double g_SessionRiskUsed = 0.0; // Acumulador de riesgo usado en el día

// Variables para Perfil de Volumen Legacy (V41 import)
#define VP_BINS 1000 
double g_VolumeProfile[VP_BINS]; 

struct MarketProfileStruct { 
   double VAH;    
   double VAL;    
   double POC;    
   bool   Ready;  
};
MarketProfileStruct MP; 

struct GapState {
  bool   ready;
  double openRTH, closePrev, highPrev, lowPrev;
  double gapPts, gapATR;
  int    dir;          
  bool   fullGap;      
  double volOpenMult;  
  datetime measuredAt;
};
GapState GS = {false};

// Prototipos necesarios para evitar errores de orden
double Institutional_ComputeLots(double stopPts);

// Prototipos (deben estar en global, antes de usarlos)
bool CalcGapMetricsUS500(GapState &gs);
bool GapFadeSignalUS500(bool &isLong);
bool GapContSignalUS500(bool &isLong);
// ===== FIN SHIM =====

bool OpenDriveSignal(bool &wantLong, double &entry, double &stop);
//======================== ESTRUCTURAS / ESTADO =====================
struct ProfileLevels { 
    double POC, VAH, VAL, HVN, LVN; 
    double High, Low; // <--- NUEVO: Guardamos el rango total (RTH High/Low)
    datetime day; 
    bool valid; 
};

enum ENUM_BIAS { BIAS_BALANCE=0, BIAS_TREND=1 };
enum SETUP_TYPE {
  ST_NONE=0, ST_BREAK=1, ST_RETEST=2, ST_FADE=3,
  ST_IB_DIRECT_BREAK=4,
  ST_GAP_FADE=6,
  ST_GAP_CONT=7,
  ST_OII=8,
  ST_OPEN_DRIVE=9            // <-- NUEVO
};

struct DayState {
  // IB
  double  IB_high, IB_low;  bool IB_ready;
  // VA previo
  ProfileLevels prevVA; bool prevVAok;
  // Control
  int     tradesToday; bool reentryLocked;
  datetime sessionStartDT, sessionEndDT, IB_endDT, dayDate;
  // Posición
  bool    havePos, isLong, breakEvenSet, scaled1;
  double  posEntry, posSL, posTP, posRiskPts, posVolume;
  datetime posEntryTime;
  // Risk guard
  double  todayPnL; int consecLosses; datetime lastLossTime;
  bool    hardStopped;
  // Intentos por día
  bool    triedBreakLong, triedBreakShort, triedRetestLong, triedRetestShort;
  // Último setup
  SETUP_TYPE lastSetup;
  // Cooldown
  datetime lastOpenTime;
  // Overnight
  bool    ON_ready;
  double  ON_high, ON_low, ON_open, ON_close;
  double  ON_rangePts, ON_driftPts;
  int     ON_imbalance; // +1=overnight "largo" (subió), -1=overnight "corto" (bajó), 0=neutral
  double peakProfPts;
  // --- Estado para BreakoutSignal ---
bool   breakout_armedLong;
bool   breakout_armedShort;
double breakout_armLevelLong;
double breakout_armLevelShort;
double breakout_prevMid;

datetime lastDeltaBarTime;
double   lastDelta, lastDeltaBuyVol, lastDeltaSellVol;
};
DayState DS;

// === CONTROL DE BARRAS NUEVAS (añadir tras tus globales existentes) ===
datetime g_LastM1Bar = 0;
datetime g_LastM5Bar = 0;

//======================== GLOBALES VP / INDICADORES ================
#define MAX_VA_STORE 16
ProfileLevels VAStore[MAX_VA_STORE]; int VAcount=0;
int hATR_D1 = INVALID_HANDLE;
int hEMA_Fast_M15 = INVALID_HANDLE;
int hEMA_Slow_M15 = INVALID_HANDLE;
double vpMin=0; int vpBins=0; double volAvgBin=0; double vpMaxVol=0; double VP_BinPointsPts=0;
double volBins[]; datetime lastVPdraw=0;
// --- VP HTF (semanal / mensual)
ProfileLevels VPW; bool VPW_ok=false;  // Weekly
ProfileLevels VPM; bool VPM_ok=false;  // Monthly

double g_fadeRejHigh = 0.0, g_fadeRejLow = 0.0; // extremos de la vela de rechazo detectada
double g_fadeTrigLvl = 0.0;                     // nivel de disparo (stop-entry)

bool     g_peak_lock       = false;
datetime g_peak_lock_time  = 0;
datetime g_peak_ts         = 0;

//======================== PROP FIRM RISK MANAGEMENT ===============
double   g_InitialBalance        = 0.0;  // Balance inicial de la cuenta (OnInit)
double   g_DailyStartBalance     = 0.0;  // Balance al inicio del día (cambio DayOfYear)
int      g_CurrentDayOfYear      = -1;   // Día del año (detectar cambio de día)
bool     g_DailyLossLimitHit    = false; // Límite diario alcanzado
bool     g_TotalDrawdownLimitHit = false;// Hard Stop permanente

// Defensa en profundidad
double   g_PeakDailyEquity       = 0.0;  // Máxima equidad del día (protector de ganancias)
bool     g_DailyProfitProtectorActive = false; // Trailing de ganancias diarias activo

//======================== MISC =====================================
MqlTick g_tick; int g_digits; double g_point;
const int MinStopPoints=6, MaxStopPoints=2000;
SETUP_TYPE g_curSetup = ST_NONE;
bool g_isONtrade = false;

// MODULE 6: Trade clustering control globals
bool   g_lastTradeDirLong = false;     // Direction of last closed trade
bool   g_lastTradeWasLoss = false;     // Was last trade a loss?
datetime g_lastTradeCloseTime = 0;     // When last trade closed

// ==========================================================================
// [CORRECCIÓN 1: ESTRUCTURAS Y PROTOTIPOS FALTANTES]
// Pegar esto DEBAJO de "DayState DS;" y ANTES de cualquier función.
// ==========================================================================

// Estructura para niveles (necesaria para GetQuantitativeLevels)
struct QLevel {
   double price;
   string tag;
};

// Prototipos de funciones (Forward Declarations) para evitar errores de compilación
void   AddLevel(QLevel &arr[], double price, string tag);
double Institutional_ComputeLots(double stopPts);
void   ManagePosition_QuantLevels(); 
bool   CheckDailyProfitProtector();
bool   IsInLossCooldown();
bool   PeakDDGuardOK();
void   UpdateMarketRegime();
void   ResetPermissions();
void   ApplyRegimePermissions();
void   UpdateIncrementalVP();
void   ResetVolumeProfile();
bool   CheckMaxDrawdown();
bool   CheckDailyLoss();
double GetEffectiveRiskPercent();

//======================== PROTOTIPOS ===============================
bool ParseHHMM(const string hhmm,int &hh,int &mm);
datetime DayStart(datetime t);
datetime TodayAt(int hh,int mm);
int CopyRatesSpan(const string sym, ENUM_TIMEFRAMES tf, datetime fromT, datetime toT, MqlRates &out[]);
long CopyTicksSpan(const string sym, datetime fromT, datetime toT, MqlTick &ticks[]);
double TickToPrice(const MqlTick &tk);
bool BuildVolumeProfile(datetime fromT, datetime toT, double &pMin, double &pMax, double &tick,
                        long &totalVol, double &POCprice, long &POCvol, int &pocIndex,
                        double &avgBin, double &maxVol, double &minPrice, int &binsOut);
void ComputeVAHVALFromPOC(int pocIndex, long totalVol, double pMin, double &VAH, double &VAL);
double FindPrimaryLVN();
bool CalculateProfile(datetime fromT, datetime toT, ProfileLevels &pl);
bool EnsurePrevVA();
void PushVA(const ProfileLevels &pl);
bool GetLatestPrevVA(ProfileLevels &outPrev);
void ExpireVAWithoutRetest();
bool SetupSessionTimes();
void UpdateIBIfWindow();
void EnsureIBFallback();
double TickValuePerPoint();
double ComputeLots(double stopPts);
double VARangeWidth();
double IBRange();
bool SpreadOK();
bool NearPOC(double price);
ENUM_BIAS SessionBias();
bool ComputeDeltaMinutes(int minutes, double &delta, double &buyVol, double &sellVol);
bool BreakoutSignal(bool &isLong, double &entryLevel);
bool RetestSignal(bool &isLong);
bool FadeSignal(bool &isLong);
// --- PROTOTIPOS NUEVOS ---
bool IB_DirectBreakoutSignal(bool &isLong);
// -------------------------
double ATR_M5(int period);
double GetATRbufferPoints();
void   ComputeInitialSLTP(bool isLong,double entry,double &SL,double &TP,double rrTarget);
bool RiskGuardOK();
void UpdateDailyResetIfNeeded();
void Journal(string msg);
double TickStep();
double StepNormalize(double p);
int    StopsLevelPts();
bool   PreparePendingParams(bool isLong, double &orderPrice, double &sl, double &tp, string &why);
bool CanOpen();
bool OpenMarket(bool isLong,double slPrice,double tpPrice,const string tag,double &lotsOut);
bool PlaceStopOrder(bool isLong,double level,double slPrice,double tpPrice,const string tag,double &lotsOut);
void UpdateIntradayVP();
void TrailByHVNLVN();
void TrailByATR();
void ManagePosition();
string Upper(const string src);
string Trim (const string s);
bool   IsIndexSymbol();
bool   TrendOK(bool isLong);
double EMAValue(int handle,int shift);
bool   VolumeOK_Breakout(double mult);
bool   VolumeOK_Retest(double mult);
bool   IBNarrowGuard();
bool   AllowedAttempt(SETUP_TYPE st,bool isLong);
bool   HavePendingNear(bool isLong,double level,double tolPts);
void   CancelStalePendings();
void   ForceFlatIfSessionEnded();
bool   ComputeOvernightStats();
bool   OvernightInventorySignal(bool &isLong);

bool CalcGapMetricsUS500(GapState &gs);
bool GapFadeSignalUS500(bool &isLong);
bool GapContSignalUS500(bool &isLong);
bool CandleConfirms(bool wantLong, ENUM_TIMEFRAMES tf, double atrMult);

// === PROP FIRM RISK MANAGEMENT PROTOTYPES ===
void UpdateDailyStartBalance();
bool CheckDailyLoss();
bool CheckMaxDrawdown();
bool CanOpenNewTrade(double stopLossPoints);
void CloseAllPositions();
void CancelAllPendingOrders();
double CalculateLotSize(double stopLossPoints, double riskPercentage);
double GetTheoreticalLot(double stopLossPoints, double riskPercentage); // Solo para debug (sin clamp a min)
double GetEffectiveRiskPercent();  // Risk Tapering: reduce risk al acercarse al 10% DD
bool CheckDailyProfitProtector(); // Cierra todo si devuelve 50% de ganancias del día
bool IsInLossCooldown();          // Revenge trading: pausa tras SL

// --- GAP acceptance helpers ---
bool TimeAboveBelowOpenN(int N, double &aboveFracOut);
bool EarlyIntradayPOC(int minutes, double &pocOut);
bool WeeklyPrevPOC(double &pocOut);

// === VP HTF (week/month) ===
datetime WeekStart(datetime t);
datetime MonthStart(datetime t);
bool PrevWeekRange(datetime today, datetime &fromT, datetime &toT, int weeksBack);
bool PrevMonthRange(datetime today, datetime &fromT, datetime &toT, int monthsBack);
bool CalculateWeeklyProfile(int weeksBack, ProfileLevels &pl);
bool CalculateMonthlyProfile(int monthsBack, ProfileLevels &pl);

// === Filtro compuesto por VP HTF ===
bool VP_HTF_TrendOK(bool wantLong);

bool FadeSignalEx(bool &isLong, double &entryLevel);
bool FadeStoppingVolumeOK(double mult);
bool FadeDeltaOK(bool shortBias);
bool FadeSignal(bool &isLong); // wrapper para compatibilidad con tu OnTick()

bool ComputeDeltaMinutesCached(int minutes, double &delta, double &buyVol, double &sellVol);


//======================== HELPERS BÁSICOS ==========================
bool ParseHHMM(const string hhmm,int &hh,int &mm){ int p=StringFind(hhmm,":"); if(p<0) return false; hh=(int)StringToInteger(StringSubstr(hhmm,0,p)); mm=(int)StringToInteger(StringSubstr(hhmm,p+1)); return !(hh<0||hh>23||mm<0||mm>59); }
datetime DayStart(datetime t){ MqlDateTime s; TimeToStruct(t,s); s.hour=0;s.min=0;s.sec=0; return StructToTime(s); }
datetime TodayAt(int hh,int mm){ MqlDateTime s; TimeToStruct(TimeCurrent(),s); s.hour=hh;s.min=mm;s.sec=0; return StructToTime(s); }
int CopyRatesSpan(const string sym, ENUM_TIMEFRAMES tf, datetime fromT, datetime toT, MqlRates &out[]){ ArraySetAsSeries(out,true); return CopyRates(sym,tf,fromT,toT,out); }
long CopyTicksSpan(const string sym, datetime fromT, datetime toT, MqlTick &ticks[]){ ArrayFree(ticks); return CopyTicksRange(sym,ticks,COPY_TICKS_ALL,fromT,toT); }
double TickToPrice(const MqlTick &tk){ if(tk.last>0.0) return tk.last; if(tk.bid>0.0 && tk.ask>0.0) return (tk.bid+tk.ask)*0.5; if(tk.bid>0.0) return tk.bid; if(tk.ask>0.0) return tk.ask; return 0.0; }

string Upper(const string src){ string tmp=src; StringToUpper(tmp); return tmp; }
string Trim(const string s){
  int L=StringLen(s); int i=0; while(i<L && StringGetCharacter(s,i)<=32) i++;
  int j=L-1; while(j>=0 && StringGetCharacter(s,j)<=32) j--;
  if(j<i) return ""; return StringSubstr(s, i, j-i+1);
}

bool CandleConfirms(bool wantLong, ENUM_TIMEFRAMES tf, double atrMult)
{
  // vela previa (shift=1)
  double o=iOpen(_Symbol,tf,1);
  double c=iClose(_Symbol,tf,1);
  double h=iHigh (_Symbol,tf,1);
  double l=iLow  (_Symbol,tf,1);

  double bodyPts   = MathAbs(c-o)/_Point;
  double topWickPt = (h - MathMax(c,o))/_Point;
  double botWickPt = (MathMin(c,o) - l)/_Point;

  // filtro ATR opcional (si atrMult>0)
  if(atrMult>0.0){
    hATR=iATR(_Symbol, tf, 14);
    if(hATR!=INVALID_HANDLE){
      double b[]; ArraySetAsSeries(b,true);
      if(CopyBuffer(hATR,0,1,1,b)>0){
        double atr=b[0];
        double minBody = atrMult * (atr/_Point);
        if(bodyPts < minBody){ IndicatorRelease(hATR); return false; }
      }
      IndicatorRelease(hATR);
    }
  }

  if(wantLong){
    // vela alcista con mecha inferior contenida
    if(c<=o) return false;
    if(botWickPt > InpCandleMaxWickPts) return false;
  }else{
    // vela bajista con mecha superior contenida
    if(c>=o) return false;
    if(topWickPt > InpCandleMaxWickPts) return false;
  }

  return (bodyPts >= InpCandleMinBodyPts);
}

bool OpenDriveInDir(bool wantLong, int bars, double minBodyPct){
  for(int i=0;i<bars;i++){
    double o=iOpen(_Symbol,PERIOD_M1,i);
    double c=iClose(_Symbol,PERIOD_M1,i);
    double h=iHigh (_Symbol,PERIOD_M1,i);
    double l=iLow  (_Symbol,PERIOD_M1,i);
    double rng = MathMax(1e-6, h-l);
    double bodyPct = (rng>0 ? 100.0*MathAbs(c-o)/rng : 0.0);
    if(wantLong){
      if(!(c>o && bodyPct>=minBodyPct)) return false;
    }else{
      if(!(c<o && bodyPct>=minBodyPct)) return false;
    }
  }
  return true;
}

// Tiempo relativo por ENCIMA del open RTH en los primeros N minutos.
// aboveFracOut = barras(M1) con close >= openRTH / total barras.
bool TimeAboveBelowOpenN(int N, double &aboveFracOut)
{
  aboveFracOut = 0.0;
  if(N<=0) return false;

  double openR = (GS.ready ? GS.openRTH : 0.0);
  if(openR<=0.0){
    int sh = iBarShift(_Symbol, PERIOD_M1, DS.sessionStartDT, true);
    if(sh<0) return false;
    openR = iOpen(_Symbol, PERIOD_M1, sh);
    if(openR<=0.0) return false;
  }

  MqlRates r[]; ArraySetAsSeries(r,true);
  int n = CopyRates(_Symbol, PERIOD_M1, DS.sessionStartDT, DS.sessionStartDT + N*60, r);
  if(n<=0) return false;

  int bars=0, above=0;
  for(int i=0;i<n;i++){
    if(r[i].close >= openR) above++;
    bars++;
  }
  if(bars<=0) return false;
  aboveFracOut = (double)above / (double)bars;
  return true;
}

// POC intradía temprano usando tu BuildVolumeProfile en [openRTH, openRTH + minutes]
bool EarlyIntradayPOC(int minutes, double &pocOut)
{
  pocOut=0.0;
  if(minutes<=0) return false;

  double pMin,pMax,tick,POCp,minPrice; long totalVol,POCv; int pocIdx,binsOut; double avgBin,maxVol;
  if(!BuildVolumeProfile(DS.sessionStartDT, DS.sessionStartDT + minutes*60,
                         pMin,pMax,tick,totalVol,POCp,POCv,pocIdx,avgBin,maxVol,minPrice,binsOut))
    return false;

  if(totalVol<=0) return false;
  pocOut = POCp;
  return true;
}

// "POC semanal" a partir de VAStore: mediana de hasta los 5 POC diarios anteriores a hoy.
// Ventaja: usas tu propio historial RTH ya guardado.
bool WeeklyPrevPOC(double &pocOut)
{
  pocOut = 0.0;
  datetime today = DayStart(TimeCurrent());

  // recoger hasta 5 POC diarios previos en los últimos ~7 días
  double tmp[]; ArrayResize(tmp, 0);
  for(int i=0;i<VAcount;i++){
    if(VAStore[i].valid && VAStore[i].day < today && (today - VAStore[i].day) <= 7*86400){
      int m = ArraySize(tmp);
      ArrayResize(tmp, m+1);
      tmp[m] = VAStore[i].POC;
    }
  }

  // si hay más de 5, quédate con los 5 más recientes
  if(ArraySize(tmp) > 5){
    // filtra por día más cercano (simple: descarta arbitrariamente los excedentes)
    ArrayResize(tmp, 5);
  }

  int n = ArraySize(tmp);
  if(n < 2) return false;

  ArraySort(tmp);
  pocOut = ((n & 1) == 1) ? tmp[n/2] : 0.5*(tmp[n/2-1] + tmp[n/2]);
  return (pocOut>0.0);
}

// Mediana de volúmenes M1 (N barras), excluyendo la actual
bool MedianVolM1(int lookback, double &medOut){
  medOut = 0.0;
  MqlRates m1[]; ArraySetAsSeries(m1,true);
  int got = CopyRates(_Symbol, PERIOD_M1, 1, MathMax(lookback, 5), m1);
  if(got < 5) return false;
  double v[]; ArrayResize(v, got);
  for(int i=0;i<got;i++) v[i] = (double)m1[i].tick_volume;
  ArraySort(v);
  medOut = ((got & 1)==1 ? v[got/2] : 0.5*(v[got/2 - 1] + v[got/2]));
  return (medOut>0.0);
}

// ¿Hubo "stopping volume" en la vela M1 cerrada (shift=1)?
bool FadeStoppingVolumeOK(double mult){
  double med=0.0; if(!MedianVolM1(20, med)) return true; // si no hay datos, no bloquees
  long v1 = (long)iVolume(_Symbol, PERIOD_M1, 1);
  return ( (double)v1 >= mult * med );
}

// ¿Delta alineado con el rechazo (opcional)?
bool FadeDeltaOK(bool wantShort){
  if(!InpFade_UseDelta) return true;
  double d,bv,sv;
  if(!ComputeDeltaMinutesCached(InpFade_DeltaMinutes, d, bv, sv)) return true;
  return (wantShort ? (d<=0.0) : (d>=0.0));
}

// Tipos y helpers (enum/struct + FillBase/Apply*/Parse/Build)
enum StratId { STRAT_FADE, STRAT_OII, STRAT_GAP_FADE, STRAT_GAP_CONT, STRAT_BO_RET, STRAT_BO_DIR, STRAT_UNKNOWN };

struct ExitProfile {
  bool useScaleOut; double scale1R, scale1Frac, scale2R; bool BEatScale1;
  bool useBE; double BER; double BEbufPts; int BEminHoldSec;
  bool useNoGiveback; double givebackFrac;
  bool useHVNLVN; double trailBufPts; double hvnMult; double lvnMult; bool trailOnlyAfterBE;
  bool useATRtrail; int ATRperiod; double ATRmult;
  int maxMinutesInTrade;
 };
ExitProfile gExitProfile;   // perfil global real

void FillBase(ExitProfile &p){
  p.useScaleOut      = InpUseScaleOut;
  p.scale1R          = InpScale1_R;
  p.scale1Frac       = InpScale1_Frac;
  p.scale2R          = InpScale2_R;
  p.BEatScale1       = InpBEatScale1;

  p.useBE            = InpUseBEat1R;
  p.BER              = InpBE_RMultiple;
  p.BEbufPts         = InpBE_BufferPoints;
  p.BEminHoldSec     = InpBE_MinHoldSeconds;

  p.useNoGiveback    = InpUseNoGiveback;
  p.givebackFrac     = InpGivebackFrac;

  p.useHVNLVN        = InpUseHVNLVNtrail;
  p.trailBufPts      = InpTrailBufferPoints;
  p.hvnMult          = InpHVN_ThresholdMult;
  p.lvnMult          = InpLVN_ThresholdMult;
  p.trailOnlyAfterBE = InpTrailOnlyAfterBE;

  p.useATRtrail      = InpUseATRtrailing;
  p.ATRperiod        = InpATRperiodTrail;
  p.ATRmult          = InpTrail_ATR_Mult;

  p.maxMinutesInTrade= InpMaxMinutesInTrade;
}

// - Overrides (ejemplos)
void ApplyFade(ExitProfile &p){
  p.useScaleOut=InpFADE_useScaleOut; p.scale1R=InpFADE_scale1R; p.scale1Frac=InpFADE_scale1Frac; p.scale2R=InpFADE_scale2R;
  p.useBE=InpFADE_useBE; p.BEatScale1=InpFADE_BEatScale1; p.BER=InpFADE_BER; p.BEbufPts=InpFADE_BEbufPts; p.BEminHoldSec=InpFADE_BEmin;
  p.useNoGiveback=InpFADE_useNoGiveback; p.givebackFrac=InpFADE_giveback;
  p.useHVNLVN=InpFADE_useHVNLVN; p.trailBufPts=InpFADE_trailBuf;
  p.useATRtrail=InpFADE_useATR; p.ATRperiod=InpFADE_ATRp; p.ATRmult=InpFADE_ATRm;
  p.maxMinutesInTrade=InpFADE_maxMin;
}
void ApplyOII(ExitProfile &p){
  p.useScaleOut=InpOII_useScaleOut; p.scale1R=InpOII_scale1R; p.scale1Frac=InpOII_scale1Frac; p.scale2R=InpOII_scale2R;
  p.useBE=InpOII_useBE; p.BEatScale1=InpOII_BEatScale1; p.BER=InpOII_BER; p.BEbufPts=InpOII_BEbufPts; p.BEminHoldSec=InpOII_BEmin;
  p.useNoGiveback=InpOII_useNoGiveback; p.givebackFrac=InpOII_giveback;
  p.useHVNLVN=InpOII_useHVNLVN; p.trailBufPts=InpOII_trailBuf;
  p.useATRtrail=InpOII_useATR; p.ATRperiod=InpOII_ATRp; p.ATRmult=InpOII_ATRm;
  p.maxMinutesInTrade=InpOII_maxMin;
}

StratId ParseStrat(const string c){
  if(StringFind(c,"FADE",0)==0)   return STRAT_FADE;
  if(StringFind(c,"BO_RET",0)==0) return STRAT_BO_RET;
  if(StringFind(c,"BO_DIR",0)==0) return STRAT_BO_DIR;
  if(StringFind(c,"OII",0)==0)    return STRAT_OII;
  if(StringFind(c,"GAPF",0)==0)   return STRAT_GAP_FADE;
  if(StringFind(c,"GAPC",0)==0)   return STRAT_GAP_CONT;
  return STRAT_UNKNOWN;
}

void BuildProfileFor(const StratId id, ExitProfile &p){
  FillBase(p);
  switch(id){
    case STRAT_FADE:     if(InpUseExitOverride_FADE)     ApplyFade(p);   break;
    case STRAT_OII:      if(InpUseExitOverride_OII)      ApplyOII(p);     break;
    // TODO: añadir Apply para OII, GAP_FADE, GAP_CONT, BO_DIR
    default: break;
  }
}

// --- WRAPPERS SEGUROS PARA MODIFICAR STOPS ---
// Asume que YA hay una posición seleccionada (por símbolo o por ticket)
bool SafePositionModifySelected(const string sym, double requestedSL, double requestedTP)
{
   if(!PositionSelect(sym)) return false;

   long type = PositionGetInteger(POSITION_TYPE);
   double curSL = PositionGetDouble(POSITION_SL);
   double curTP = PositionGetDouble(POSITION_TP);
   
   double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(point <= 0.0) point = _Point;

   // Normalización de precios
   double newSL = NormalizeDouble(requestedSL, _Digits);
   double newTP = NormalizeDouble(requestedTP, _Digits);

   // Si vienen en 0 o no cambian, ignorar
   if(newSL <= 0.0) newSL = curSL;
   if(newTP <= 0.0) newTP = curTP;
   if(MathAbs(newSL - curSL) < point && MathAbs(newTP - curTP) < point) return false;

   // --- VALIDACIÓN DE DISTANCIA MÍNIMA (STOPS LEVEL) ---
   long stopLevel = (long)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stopLevel * point;
   
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);

   // Validación Lógica: ¿El SL está del lado correcto del precio?
   if(type == POSITION_TYPE_BUY) {
      // Para Buy, SL debe estar debajo del Bid actual
      if(newSL > 0.0 && newSL >= (bid - minDist)) {
         if(InpDebugMode) PrintFormat("SL REJECT: Buy SL %.5f muy cerca o sobre Bid %.5f", newSL, bid);
         return false; 
      }
   }
   else if(type == POSITION_TYPE_SELL) {
      // Para Sell, SL debe estar sobre el Ask actual
      if(newSL > 0.0 && newSL <= (ask + minDist)) {
         if(InpDebugMode) PrintFormat("SL REJECT: Sell SL %.5f muy cerca o bajo Ask %.5f", newSL, ask);
         return false; 
      }
   }

   CTrade tr;
   tr.SetExpertMagicNumber(InpMagic);
   tr.SetDeviationInPoints(InpSlippage);

   if(!tr.PositionModify(sym, newSL, newTP)) {
      if(InpDebugMode) PrintFormat("Error Modificando: %d", _LastError);
      return false;
   }
   return true;
}

// Versión por símbolo (_Symbol) para tu gestión basada en DS
bool SafePositionModifySymbol(const string sym, double requestedSL, double requestedTP)
{
   if(!PositionSelect(sym))
      return false;
   return SafePositionModifySelected(sym, requestedSL, requestedTP);
}

// Modificar SL/TP por ticket (usa wrapper seguro)
bool PositionModifyByTicket(const ulong ticket, const double requestedSL, const double requestedTP)
{
   if (!::PositionSelectByTicket(ticket))
      return false;

   string sym = (string)PositionGetString(POSITION_SYMBOL);
   return SafePositionModifySelected(sym, requestedSL, requestedTP);
}

// Precio actual por ticket
double PositionPriceCurrentByTicket(const ulong ticket) {
   if (!::PositionSelectByTicket(ticket)) return 0.0;
   string sym = (string)PositionGetString(POSITION_SYMBOL);
   long   typ = (long)PositionGetInteger(POSITION_TYPE);
   return (typ == POSITION_TYPE_BUY) ? SymbolInfoDouble(sym, SYMBOL_BID)
                                     : SymbolInfoDouble(sym, SYMBOL_ASK);
}

// Tiempo de apertura por ticket
datetime PositionOpenTimeByTicket(const ulong ticket) {
   if (!::PositionSelectByTicket(ticket)) return (datetime)0;
   return (datetime)PositionGetInteger(POSITION_TIME);
}

void ManagePosition(const ulong ticket, const ExitProfile &p) {
   if (!::PositionSelectByTicket(ticket)) return;

   string  sym   = (string)PositionGetString(POSITION_SYMBOL);
   long    typ   = (long)PositionGetInteger(POSITION_TYPE);
   double  open  = PositionGetDouble(POSITION_PRICE_OPEN);
   double  sl    = PositionGetDouble(POSITION_SL);
   double  tp    = PositionGetDouble(POSITION_TP);
   double  pxNow = (typ == POSITION_TYPE_BUY) ? SymbolInfoDouble(sym, SYMBOL_BID)
                                              : SymbolInfoDouble(sym, SYMBOL_ASK);
   datetime tOpen = (datetime)PositionGetInteger(POSITION_TIME);

   // Break-even (ejemplo)
   if (p.useBE) {
      const int holdSec = (int)(TimeCurrent() - tOpen);
      if (holdSec >= p.BEminHoldSec) {
         const double be = (typ == POSITION_TYPE_BUY)
                           ? (open + p.BEbufPts * _Point)
                           : (open - p.BEbufPts * _Point);

         const bool betterForBuy  = (typ == POSITION_TYPE_BUY  && (sl < be || sl == 0.0));
         const bool betterForSell = (typ == POSITION_TYPE_SELL && (sl > be || sl == 0.0));
         if (betterForBuy || betterForSell)
            PositionModifyByTicket(ticket, be, tp);
      }
   }

   if(p.maxMinutesInTrade > 0 && (TimeCurrent()-tOpen) >= p.maxMinutesInTrade*60){
      trade.PositionClose(sym);
      Journal("TIME-STOP exit");
      return;
   }
}


// Versión parametrizada (recomendada)
void ManageAllPositions(const ExitProfile &p) {
    for (int i = PositionsTotal() - 1; i >= 0; --i) {  
       ulong ticket = PositionGetTicket(i); // <-- 1. OBTENER TICKET POR ÍNDICE
       if(ticket == 0) continue; // <-- Comprobación de seguridad
       ManagePosition(ticket, p); // <-- 2. PASAR EL TICKET A TU GESTOR
    }
}

// Wrapper para compatibilidad con tu llamada actual (ajusta DS.exit / DS.exitProfile al tuyo)
void ManageAllPositions() {
   ManageAllPositions(gExitProfile);
}

// ======================== HOOK DE DEBUG ==========================
// Variable global para evitar spam en el log
string g_lastDebugMsg = "";

// Función helper para imprimir el estado SÓLO cuando cambia
void DebugPrint(string reason)
{
    // No imprimir si el debug está apagado o si el mensaje es el mismo que el anterior
    if(!InpDebugMode || reason == g_lastDebugMsg)
        return; 
        
    PrintFormat("[%s] Filter State: %s", TimeToString(TimeCurrent()), reason);
    g_lastDebugMsg = reason;
}

// [MODIFICACIÓN 1: EARLY DAY LOSS GUARD]
bool EarlyDayLossGuard()
{
   if(!InpUsePropFirmMode) return true;
   // Si aún no hay balance inicial del día registrado, asumimos OK
   if(g_DailyStartBalance <= 0) return true;

   datetime now = TimeCurrent();
   // Si ya pasamos la ventana crítica (ej. 2 horas), desactivar guardia
   if(now > DS.sessionStartDT + InpEarlyLossMinutes*60)
      return true; 

   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double ddPct = (g_DailyStartBalance > 0) ? (g_DailyStartBalance - eq) / g_DailyStartBalance * 100.0 : 0.0;

   if(ddPct >= InpEarlyLossBlockPct)
   {
      // Si perdemos X% en la apertura, matamos el día. Mañana será otro día.
      if(InpDebugMode) Print("EARLY DAY LOSS GUARD ACTIVATED -> Trading disabled today.");
      DS.hardStopped = true; // Hard stop del día
      return false;
   }
   return true;
}

// [MODIFICACIÓN 3: VOLATILITY EXPANSION GUARD]
bool VolatilityExpansionGuard()
{
   double atrM5 = ATR_M5(14); // Tu helper existente
   
   // ATR Diario para contexto
   int h = iATR(_Symbol, PERIOD_D1, 20);
   if(h == INVALID_HANDLE) return true; // Si falla, permitimos operar
   double buf[]; ArraySetAsSeries(buf,true);
   if(CopyBuffer(h,0,0,1,buf)<=0) { IndicatorRelease(h); return true; }
   double atrD1 = buf[0];
   IndicatorRelease(h);

   if(atrD1 <= 0 || atrM5 <= 0) return true;

   double intradayATRpts = atrM5 / _Point;
   double dailyATRpts    = atrD1 / _Point;

   // Si la volatilidad en M5 es casi el doble que la diaria promedio -> PÁNICO/NOTICIA
   double ratio = intradayATRpts / dailyATRpts;

   if(ratio > InpATRExpansionBlock)
   {
      if(InpDebugMode) PrintFormat("VOLATILITY EXPANSION GUARD: M5 ATR is %.1fx Daily ATR -> Paused", ratio);
      return false;
   }
   return true;
}

// [MODIFICACIÓN 4: OVERNIGHT RANGE GUARD - VERSIÓN DEBUG & PERMISIVA]
bool OvernightRangeGuard()
{
   // Si no hay datos de ON, pasamos (permitimos operar)
   if(!DS.ON_ready) return true; 

   double atr = ATR_M5(14);
   if(atr <= 0) return true;

   double onRangePts = (DS.ON_high - DS.ON_low) / _Point;
   double atrPts     = atr / _Point;
   
   // Límite calculado
   double limitPts = atrPts * InpMaxONRangeATR;

   // DIAGNÓSTICO: Imprimir siempre para ver qué está pasando
   if(InpDebugMode) {
       PrintFormat("[ON GUARD CHECK] ON_Range: %.1f pts | ATR: %.1f pts | Limit (%.1fx): %.1f pts", 
                   onRangePts, atrPts, InpMaxONRangeATR, limitPts);
   }

   // Si el rango nocturno es gigante...
   if(onRangePts > limitPts)
   {
      // --- CAMBIO CLAVE: Sube el umbral o hazlo solo Warning ---
      // Si el input InpMaxONRangeATR es bajo (ej. 1.5), esto bloqueará todo.
      // Aquí forzamos un desbloqueo si el límite parece absurdamente bajo.
      
      string msg = StringFormat("Overnight Range too large (%.1f > %.1f)", onRangePts, limitPts);
      
      // Si quieres que SOLO avise pero DEJE operar, descomenta la línea de abajo:
      // Print("WARNING: " + msg + " -> Allowing trade anyway for testing."); return true; 

      if(InpDebugMode) Print(msg + " -> No trading today");
      return false; // Mantenemos el bloqueo, PERO sube el Input a 5.0 o 8.0
   }
   
   return true;
}

// [CORRECCIÓN 3: CanOpenReason ESTRUCTURADA]
string CanOpenReason()
{
    // 1. CHEQUEOS DE RIESGO GLOBALES
    if(!RiskGuardOK()) {
        if(DS.hardStopped) return "Risk Guard: HARD STOP Diario activado";
        if(InpUsePropFirmMode) {
           double currentEq = AccountInfoDouble(ACCOUNT_EQUITY);
           double hardStopLvl = g_InitialBalance * (1.0 - (InpMaxTotalDrawdownPct - 0.5)/100.0);
           if(currentEq < hardStopLvl) return "Risk Guard: Virtual Hard Stop (9.5% DD)";
        }
        return "Risk Guard: General Block";
    }
    
    // 2. FILTROS DE EVENTOS
    if(NewsWindowActive()) return "Filtro: Noticia (News Guard) activa";

    // 3. FILTROS DE GESTIÓN
    if(DS.tradesToday >= InpMaxTradesPerDay) return "Filtro: Max Trades Per Day alcanzado";
    if(!InpAllowHedge && PositionSelect(_Symbol)) return "Filtro: Posición ya abierta (Hedge=false)";
    if(!InpReenterAfterTP && DS.reentryLocked) return "Filtro: Re-entry bloqueado después de TP";
    
    // 4. FILTROS DE TIEMPO
    datetime now = TimeCurrent();
    if(now > DS.sessionEndDT - InpLastEntryCutoffMin*60) return "Filtro: Hora de 'Last Entry Cutoff' pasada";
    
    // Cooldowns
    int cooldownSec = InpUsePropFirmMode ? (InpLossCooldownMinutes * 60) : InpExitCooldownSeconds;
    if(cooldownSec > 0 && DS.lastLossTime > 0){
       if(now - DS.lastLossTime < cooldownSec) return "Filtro: Cooldown después de Cierre/Pérdida";
    }
    if(DS.lastOpenTime > 0 && (now - DS.lastOpenTime) < InpCooldownAfterEntrySec) return "Filtro: Cooldown después de Entrada";

    // 5. NUEVOS GUARDIAS (DEFENSA EN PROFUNDIDAD)
    if(!EarlyDayLossGuard())        return "Risk Guard: Early Day Loss Limit Hit";
    if(!VolatilityExpansionGuard()) return "Filtro: Volatility Expansion (Spike)";
    if(!OvernightRangeGuard())      return "Filtro: Overnight Range Extreme (Chop)";

    return "OK"; // Pasa todos los filtros
}
// ====================== FIN HOOK DE DEBUG ======================

datetime g_lastGapPrint = 0; // para limitar el spam del log [GAP] measure


double SpreadPts(){
MqlTick tk; if(!SymbolInfoTick(_Symbol, tk)) return -1.0;
return (tk.ask - tk.bid) / _Point;
}


string SetupName(SETUP_TYPE s){
switch(s){
case ST_BREAK: return "ST_BREAK";
case ST_RETEST: return "ST_RETEST";
case ST_FADE: return "ST_FADE";
case ST_IB_DIRECT_BREAK: return "ST_IB_DIRECT_BREAK";
case ST_GAP_FADE: return "ST_GAP_FADE";
case ST_GAP_CONT: return "ST_GAP_CONT";
case ST_OII: return "ST_OII";
default: return "ST_NONE";
}
}


void TelemetryEntry(const string phase, const string setup, bool isLong,
double entry, double sl, double tp, double lots)
{
double stopPts = MathAbs(entry - sl) / _Point;
double takePts = MathAbs(tp - entry) / _Point;
double RR = (stopPts>0.0 ? takePts/stopPts : 0.0);
string dir = (isLong? "LONG" : "SHORT");


string msg = StringFormat(
"TELEM %s %s entry=%.5f SL=%.5f TP=%.5f lots=%.2f stopPts=%.1f takePts=%.1f RR=%.2f setup=%s",
phase, dir, entry, sl, tp, lots, stopPts, takePts, RR, setup
);
Journal(msg);
if(InpDebugMode) Print(msg);
}


void DumpGateState(const bool inGapWindow)
{
string reason = CanOpenReason();
double sp = SpreadPts();


string msg = StringFormat(
"GATE sp=%.1f inGap=%s news=%s hardStop=%s consec=%d trades=%d reentry=%s prevVA=%s IB=%s",
sp,
(inGapWindow?"Y":"N"),
(InpUseNewsGuard && NewsWindowActive()?"Y":"N"),
(DS.hardStopped?"Y":"N"),
DS.consecLosses,
DS.tradesToday,
(DS.reentryLocked?"Y":"N"),
(DS.prevVAok?"Y":"N"),
(DS.IB_ready?"Y":"N")
);
if(reason!="OK") msg += " reason=" + reason;
if(InpDebugMode) Print(msg);
Journal(msg);
}

//======================== DELTA (opcional) =========================
bool ComputeDeltaRange(datetime fromT, datetime toT, double &delta, double &buyVol, double &sellVol){
  delta=0.0; buyVol=0.0; sellVol=0.0;
  MqlTick ticks[]; long n=CopyTicksSpan(_Symbol,fromT,toT,ticks);
  if(n<=0) return false;
  double prevP=0.0;
  for(long i=0;i<n;i++){
    const MqlTick tk=ticks[i]; double v=(tk.volume>0?(double)tk.volume:1.0); bool flagged=false;
    #ifdef TICK_FLAG_BUY
      if((tk.flags & TICK_FLAG_BUY)!=0){ buyVol+=v; flagged=true; }
    #endif
    #ifdef TICK_FLAG_SELL
      if((tk.flags & TICK_FLAG_SELL)!=0){ sellVol+=v; flagged=true; }
    #endif
    if(!flagged){
      double p=TickToPrice(tk);
      if(prevP>0.0){ if(p>prevP) buyVol+=v; else if(p<prevP) sellVol+=v; }
      prevP=p;
    }
  }
  delta=buyVol-sellVol;
  return (buyVol+sellVol)>0.0;
}
bool ComputeDeltaMinutes(int minutes, double &delta, double &buyVol, double &sellVol){
  datetime toT=TimeCurrent(), fromT=toT-minutes*60; return ComputeDeltaRange(fromT,toT,delta,buyVol,sellVol);
}

bool ComputeOvernightStats(){
  // Overnight = desde el fin de RTH de AYER hasta el inicio de RTH de HOY
  datetime onFrom = DS.sessionEndDT - 86400;
  datetime onTo   = DS.sessionStartDT;
  if(onTo <= onFrom) { DS.ON_ready=false; DS.ON_imbalance=0; return false; }

  MqlRates r[]; ArraySetAsSeries(r,true);
  int n = CopyRates(_Symbol, PERIOD_M1, onFrom, onTo, r);
  if(n<=0){ DS.ON_ready=false; DS.ON_imbalance=0; return false; }

  double hi=-DBL_MAX, lo=DBL_MAX;
  for(int i=0;i<n;i++){ if(r[i].high>hi) hi=r[i].high; if(r[i].low<lo) lo=r[i].low; }
  if(!(hi>lo)){ DS.ON_ready=false; DS.ON_imbalance=0; return false; }

  // OPEN = open de la primera barra >= onFrom; CLOSE = close de la última barra < onTo
  int shFirst = iBarShift(_Symbol, PERIOD_M1, onFrom, true);
  int shLast  = iBarShift(_Symbol, PERIOD_M1, onTo,   true);
  if(shFirst<0) shFirst = n-1;
  if(shLast <0) shLast  = 0;

  double onOpen  = iOpen (_Symbol, PERIOD_M1, shFirst);
  double onClose = iClose(_Symbol, PERIOD_M1, shLast+1); // barra anterior al inicio de RTH
  if(onClose<=0) onClose = r[0].close;

  DS.ON_high   = hi;
  DS.ON_low    = lo;
  DS.ON_open   = onOpen;
  DS.ON_close  = onClose;
  DS.ON_rangePts = (hi - lo) / _Point;
  DS.ON_driftPts = (onClose - onOpen) / _Point;
  DS.ON_ready    = true;

  // "Imbalance": rango y desplazamiento suficientes y direccionalidad del close vs open
  DS.ON_imbalance = 0;
  if(DS.ON_rangePts >= InpOII_MinRangePts && MathAbs(DS.ON_driftPts) >= InpOII_MinDriftPts){
    DS.ON_imbalance = (DS.ON_driftPts > 0 ? +1 : -1);
  }
  return DS.ON_ready;
}

// ==========================================================================
// [SEÑAL OII: SOLO LARGOS (BIAS ALCISTA ESTRUCTURAL)]
// ==========================================================================
bool OvernightInventorySignal(bool &isLong){
   isLong = false;
   if(!InpUseOvernightInventory || !DS.ON_ready) return false;

   // Ventana horaria estricta
   if(TimeCurrent() > DS.sessionStartDT + 60*60) return false;

   if(DS.ON_imbalance == 0) return false;

   // --- FILTRO DE DIRECCIÓN ---
   
   // Si el inventario es CORTO (el precio bajó en la noche), buscamos COMPRA.
   // ESTA ES LA ESTRATEGIA GANADORA.
   if(DS.ON_imbalance < 0){ 
      isLong = true; 
      return true; 
   }
   
   // Si el inventario es LARGO (el precio subió), normalmente venderíamos.
   // PERO en índices alcistas, vender la corrección es peligroso.
   // LO BLOQUEAMOS POR DEFECTO para proteger la cuenta.
   else if(DS.ON_imbalance > 0){ 
      return false; // Ignorar señal de venta OII
   }

   return false;
}

bool ComputeDeltaMinutesCached(int minutes, double &delta, double &buyVol, double &sellVol){
  // Usa la M1 cerrada (shift=1) como "reloj"
  datetime m1time = iTime(_Symbol, PERIOD_M1, 1);
  if(m1time == 0) return ComputeDeltaMinutes(minutes, delta, buyVol, sellVol);

  if(DS.lastDeltaBarTime == m1time){
    delta   = DS.lastDelta;
    buyVol  = DS.lastDeltaBuyVol;
    sellVol = DS.lastDeltaSellVol;
    return true;
  }

  if(!ComputeDeltaMinutes(minutes, delta, buyVol, sellVol)) return false;
  DS.lastDeltaBarTime = m1time;
  DS.lastDelta        = delta;
  DS.lastDeltaBuyVol  = buyVol;
  DS.lastDeltaSellVol = sellVol;
  return true;
}

//======================== PERFIL DE VOLUMEN ========================
bool BuildVolumeProfile(datetime fromT, datetime toT, double &pMin, double &pMax, double &tick,
                        long &totalVol, double &POCprice, long &POCvol, int &pocIndex,
                        double &avgBin, double &maxVol, double &minPrice, int &binsOut)
{
  pMin=DBL_MAX; pMax=-DBL_MAX; totalVol=0; POCvol=0; pocIndex=0; avgBin=0; maxVol=0;
  tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE); if(tick<=0) tick=_Point;
  VP_BinPointsPts = InpVP_BinPoints*_Point; if(VP_BinPointsPts<=0) VP_BinPointsPts=2.0*_Point;

  MqlTick ticks[]; long tn=CopyTicksSpan(_Symbol,fromT,toT,ticks);
  if(tn>0){
    for(long t=0;t<tn;t++){ double p=TickToPrice(ticks[t]); if(p<pMin) pMin=p; if(p>pMax) pMax=p; }
    if(!(pMax>pMin)) return false;
    int bins=(int)MathMin((long)InpMaxBins,(long)MathCeil((pMax-pMin)/VP_BinPointsPts)+2); if(bins<2) bins=2;
    ArrayResize(volBins,bins); ArrayInitialize(volBins,0.0);
    long best=0; int besti=0;
    for(long t=0;t<tn;t++){
      double p=TickToPrice(ticks[t]); int idx=(int)MathFloor((p-pMin)/VP_BinPointsPts);
      if(idx<0) idx=0; if(idx>=bins) idx=bins-1;
      double v=(double)(ticks[t].volume>0?ticks[t].volume:1.0);
      volBins[idx]+=v; totalVol+=(long)v; if(volBins[idx]>best){ best=(long)volBins[idx]; besti=idx; }
    }
    double sum=0; int c=0; for(int j=0;j<bins;j++){ if(volBins[j]>0){ sum+=volBins[j]; c++; if(volBins[j]>maxVol) maxVol=volBins[j]; } }
    avgBin=(c>0)? sum/(double)c:0.0;
    POCprice=pMin + besti*VP_BinPointsPts; minPrice=pMin; binsOut=bins;
    vpMin=pMin; vpBins=bins; vpMaxVol=maxVol; volAvgBin=avgBin;
    return (totalVol>0);
  }

  MqlRates r[]; int rn=CopyRatesSpan(_Symbol,InpVPTimeframe,fromT,toT,r);
  if(rn<=0) return false;
  for(int i=0;i<rn;i++){ if(r[i].low<pMin) pMin=r[i].low; if(r[i].high>pMax) pMax=r[i].high; }
  if(!(pMax>pMin)) return false;
  int bins2=(int)MathMin((long)InpMaxBins,(long)MathCeil((pMax-pMin)/VP_BinPointsPts)+2); if(bins2<2) bins2=2;
  ArrayResize(volBins,bins2); ArrayInitialize(volBins,0.0);
  long best2=0; int besti2=0;
  for(int i=0;i<rn;i++){
    int iL=(int)MathFloor((r[i].low - pMin)/VP_BinPointsPts);  if(iL<0) iL=0; if(iL>=bins2) iL=bins2-1;
    int iH=(int)MathFloor((r[i].high- pMin)/VP_BinPointsPts); if(iH<0) iH=0; if(iH>=bins2) iH=bins2-1;
    int count=MathMax(1,(iH-iL+1)); double per=(double)r[i].tick_volume/(double)count; if(per<=0) per=1.0;
    for(int k=iL;k<=iH;k++){ volBins[k]+=per; totalVol+=(long)per; if(volBins[k]>best2){ best2=(long)volBins[k]; besti2=k; } }
  }
  double sum2=0; int c2=0; double maxV=0.0; for(int j=0;j<bins2;j++){ if(volBins[j]>0){ sum2+=volBins[j]; c2++; if(volBins[j]>maxV) maxV=volBins[j]; } }
  avgBin=(c2>0)? sum2/(double)c2:0.0;
  POCprice=pMin + besti2*VP_BinPointsPts; minPrice=pMin; binsOut=bins2; vpMin=pMin; vpBins=bins2; vpMaxVol=maxV; volAvgBin=avgBin;
  return (totalVol>0);
}
void ComputeVAHVALFromPOC(int pocIndex,long totalVol,double pMin,double &VAH,double &VAL){
  long target=(long)MathRound((double)totalVol*InpVAFraction);
  long acc=(long)volBins[pocIndex]; int low=pocIndex, high=pocIndex;
  while(acc<target){
    double vl=(low-1>=0)? volBins[low-1]:-1.0;
    double vh=(high+1<vpBins)? volBins[high+1]:-1.0;
    if(vh>=vl && high+1<vpBins){ high++; acc+=(long)volBins[high]; }
    else if(low-1>=0){ low--; acc+=(long)volBins[low]; }
    else break;
  }
  VAH=pMin + high*VP_BinPointsPts; VAL=pMin + low*VP_BinPointsPts;
}
double FindPrimaryLVN(){
  if(vpBins<3) return (vpMin + 1.0*VP_BinPointsPts);
  double best=DBL_MAX; int bestIdx=-1;
  for(int i=1;i<vpBins-1;i++){ if(volBins[i]<volBins[i-1] && volBins[i]<volBins[i+1]) if(volBins[i]<best){ best=volBins[i]; bestIdx=i; } }
  if(bestIdx<0){ for(int i=1;i<vpBins-1;i++){ if(volBins[i]<best){ best=volBins[i]; bestIdx=i; } } }
  if(bestIdx<0) bestIdx=vpBins/2;
  return vpMin + bestIdx*VP_BinPointsPts;
}

bool CalculateProfile(datetime fromT, datetime toT, ProfileLevels &pl){
  double pMin,pMax,tick,POCp,minPrice; long totalVol,POCv; int pocIdx,binsOut; double avgBin,maxVol;
  if(!BuildVolumeProfile(fromT,toT,pMin,pMax,tick,totalVol,POCp,POCv,pocIdx,avgBin,maxVol,minPrice,binsOut)) return false;
  double VAH,VAL; ComputeVAHVALFromPOC(pocIdx,totalVol,pMin,VAH,VAL);
  double LVN=FindPrimaryLVN();
  
  pl.POC=POCp; pl.VAH=VAH; pl.VAL=VAL; pl.HVN=POCp; pl.LVN=LVN; 
  pl.High = pMax; // <--- NUEVO
  pl.Low  = pMin; // <--- NUEVO
  pl.valid=true; pl.day=DayStart(fromT);
  return true;
}

void PushVA(const ProfileLevels &pl){
  if(!pl.valid) return;
  for(int i=0;i<VAcount;i++){ if(VAStore[i].day==pl.day){ VAStore[i]=pl; return; } }
  if(VAcount<MAX_VA_STORE) VAStore[VAcount++]=pl;
  else { for(int i=1;i<MAX_VA_STORE;i++) VAStore[i-1]=VAStore[i]; VAStore[MAX_VA_STORE-1]=pl; }
  for(int j=VAcount-1;j>=0;j--){
    int ageDays=(int)((DayStart(TimeCurrent())-VAStore[j].day)/86400);
    if(ageDays>InpKeepVALogDays){ for(int k=j+1;k<VAcount;k++) VAStore[k-1]=VAStore[k]; VAcount--; }
  }
}
bool GetLatestPrevVA(ProfileLevels &outPrev){
  datetime today=DayStart(TimeCurrent());
  ProfileLevels best; best.valid=false;
  for(int i=0;i<VAcount;i++){ if(VAStore[i].day<today){ if(!best.valid || VAStore[i].day>best.day) best=VAStore[i]; } }
  if(best.valid){ outPrev=best; return true; }
  return false;
}
bool EnsurePrevVA(){
  if(DS.prevVAok) return true;
  datetime yStart = DS.sessionStartDT - 86400;
  datetime yEnd   = DS.sessionEndDT   - 86400;
  ProfileLevels pl; pl.valid=false;
  if(CalculateProfile(yStart, yEnd, pl)){ pl.day=DayStart(yStart); PushVA(pl); DS.prevVA=pl; DS.prevVAok=true; return true; }
  datetime today = DayStart(TimeCurrent());
  datetime d1Start = today - 86400;
  datetime d1End   = today - 1;
  if(CalculateProfile(d1Start, d1End, pl)){ pl.day=DayStart(d1Start); PushVA(pl); DS.prevVA=pl; DS.prevVAok=true; return true; }
  return false;
}

//======================== SESION / IB ==============================
bool IsIndexSymbol(){
  string t  = Upper(_Symbol);
  string wl = Upper(InpIndexWhitelist);
  int start=0;
  while(true){
    int pos=StringFind(wl,",",start);
    string tk=(pos>=0? StringSubstr(wl,start,pos-start): StringSubstr(wl,start));
    tk=Trim(tk);
    if(StringLen(tk)>0 && StringFind(t,tk)>=0) return true;
    if(pos<0) break;
    start=pos+1;
  }
  long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_CALC_MODE);
  if(mode==SYMBOL_CALC_MODE_CFD || mode==SYMBOL_CALC_MODE_FUTURES) return true;
  return false;
}
bool SetupSessionTimes(){
  if(InpUseFixedServerRTH){
    int sh,sm,eh,em;
    if(!ParseHHMM(InpFixedRTHStart,sh,sm)) return false;
    if(!ParseHHMM(InpFixedRTHEnd,  eh, em)) return false;
    DS.sessionStartDT = TodayAt(sh,sm);
    DS.sessionEndDT   = TodayAt(eh,em);
    if(DS.sessionEndDT<=DS.sessionStartDT) DS.sessionEndDT += 86400;
  }else{
    int sh,sm,eh,em; ParseHHMM("00:00",sh,sm); ParseHHMM("23:59",eh,em);
    DS.sessionStartDT=TodayAt(sh,sm); DS.sessionEndDT=TodayAt(eh,em);
  }
  DS.IB_endDT=DS.sessionStartDT + (InpIBMinutes*60);
  DS.dayDate=DayStart(TimeCurrent());
  DS.tradesToday=0; DS.reentryLocked=false; DS.IB_ready=false;
  DS.IB_high=-DBL_MAX; DS.IB_low=DBL_MAX;
  DS.havePos=false; DS.breakEvenSet=false; DS.scaled1=false; DS.hardStopped=false;
  DS.todayPnL=0.0; DS.consecLosses=0; DS.lastLossTime=0;
  DS.triedBreakLong=false; DS.triedBreakShort=false; DS.triedRetestLong=false; DS.triedRetestShort=false;
  DS.lastSetup=ST_NONE; DS.lastOpenTime=0;
 
 DS.breakout_armedLong  = false;
DS.breakout_armedShort = false;
DS.breakout_armLevelLong  = 0.0;
DS.breakout_armLevelShort = 0.0;
DS.breakout_prevMid = 0.0;
 
    // --- Overnight para hoy ---
  DS.ON_ready=false; DS.ON_high=0; DS.ON_low=0; DS.ON_open=0; DS.ON_close=0;
  DS.ON_rangePts=0; DS.ON_driftPts=0; DS.ON_imbalance=0;
  ComputeOvernightStats(); // mejor esfuerzo; si no hay datos, ON_ready=false
 
 
  return true;
}

void UpdateIBIfWindow(){
  if(DS.IB_ready) return;
  datetime now=TimeCurrent(); if(now<DS.sessionStartDT) return;
  if(now<=DS.IB_endDT){
    MqlRates r[]; int n=CopyRatesSpan(_Symbol,PERIOD_M1,DS.sessionStartDT,now,r);
    if(n>0){ for(int i=0;i<n;i++){ if(r[i].high>DS.IB_high) DS.IB_high=r[i].high; if(r[i].low<DS.IB_low) DS.IB_low=r[i].low; } }
  } else { if(DS.IB_high>-DBL_MAX && DS.IB_low<DBL_MAX) DS.IB_ready=true; }
}
void EnsureIBFallback(){
  if(DS.IB_ready) return;
  datetime now = TimeCurrent();
  if(now >= DS.sessionStartDT + InpIBMinutes*60){
    MqlRates r[]; ArraySetAsSeries(r, true);
    int n = CopyRates(_Symbol, PERIOD_M1, DS.sessionStartDT, DS.sessionStartDT + InpIBMinutes*60, r);
    if(n > 0){
      double hi=-DBL_MAX, lo=DBL_MAX;
      for(int i=0;i<n;i++){ if(r[i].high>hi) hi=r[i].high; if(r[i].low<lo) lo=r[i].low; }
      if(hi>-DBL_MAX && lo<DBL_MAX){ DS.IB_high=hi; DS.IB_low=lo; DS.IB_ready=true; }
    }
  }
}

//======================== VP HTF HELPERS ============================
datetime WeekStart(datetime t){
  MqlDateTime s; TimeToStruct(t,s);
  int dow = s.day_of_week; // 0=domingo, 1=lunes,... 6=sábado
  int delta = (dow==0 ? -6 : 1 - dow);
  datetime day0 = (datetime)(t + delta*86400);
  TimeToStruct(day0,s); s.hour=0; s.min=0; s.sec=0;
  return StructToTime(s);
}

datetime MonthStart(datetime t){
  MqlDateTime s; TimeToStruct(t,s);
  s.day=1; s.hour=0; s.min=0; s.sec=0; return StructToTime(s);
}

bool PrevWeekRange(datetime today, datetime &fromT, datetime &toT, int weeksBack){
  if(weeksBack<1) weeksBack=1;
  datetime thisW0 = WeekStart(today);
  fromT = thisW0 - (weeksBack)*7*86400;
  toT   = fromT + 7*86400 - 1;
  return (toT>fromT);
}

bool PrevMonthRange(datetime today, datetime &fromT, datetime &toT, int monthsBack){
  if(monthsBack<1) monthsBack=1;
  MqlDateTime s; TimeToStruct(today,s);
  int y=s.year, m=s.mon;
  m -= monthsBack;
  while(m<=0){ m+=12; y--; }
  MqlDateTime a = s; a.year=y; a.mon=m; a.day=1; a.hour=0; a.min=0; a.sec=0;
  fromT = StructToTime(a);
  // siguiente mes
  m++; if(m>12){ m=1; y++; }
  a.year=y; a.mon=m; a.day=1; a.hour=0; a.min=0; a.sec=0;
  toT = StructToTime(a) - 1;
  return (toT>fromT);
}

bool CalculateWeeklyProfile(int weeksBack, ProfileLevels &pl){
  datetime f,t;
  if(!PrevWeekRange(TimeCurrent(), f, t, weeksBack)) return false;
  return CalculateProfile(f,t,pl);
}

bool CalculateMonthlyProfile(int monthsBack, ProfileLevels &pl){
  datetime f,t;
  if(!PrevMonthRange(TimeCurrent(), f, t, monthsBack)) return false;
  return CalculateProfile(f,t,pl);
}

//======================== VP HTF TREND FILTER =======================
bool VP_HTF_TrendOK(bool wantLong){
  // Si no se requieren filtros HTF, aceptar
  bool needW = InpUseWeeklyVPTrendFilter;
  bool needM = InpUseMonthlyVPTrendFilter;
  if(!needW && !needM) return true;

  double mid = (SymbolInfoDouble(_Symbol,SYMBOL_BID)+SymbolInfoDouble(_Symbol,SYMBOL_ASK))*0.5;
  bool okW = (!needW || (VPW_ok && ((wantLong && mid>=VPW.POC) || (!wantLong && mid<=VPW.POC))));
  bool okM = (!needM || (VPM_ok && ((wantLong && mid>=VPM.POC) || (!wantLong && mid<=VPM.POC))));

  if(InpVPBiasRequireBoth) return (okW && okM);
  return (okW || okM);
}

//======================== MONEY MGMT ===============================
double TickValuePerPoint(){
  double tv=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
  double ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE); if(ts<=0) ts=_Point;
  double vpp=tv/ts; if(vpp<=0) vpp=1.0; return vpp;
}

// ==========================================================================
// ==========================================================================
// [RISK V4: CONSERVATIVE TAPERING — MODULE 2 REFACTOR]
// No martingale recovery. Flat risk in healthy zone, smooth taper in danger zone.
// Integrates volatility scaling from DynRiskPercent_Sqrt when available.
// ==========================================================================
double GetEffectiveRiskPercent()
{
   if(!InpUsePropFirmMode || g_InitialBalance <= 0) return InpRiskPerTrade;

   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double ddPct = (g_InitialBalance - currentEquity) / g_InitialBalance * 100.0;

   // --- VOLATILITY SCALING (replaces separate DynRiskPercent functions) ---
   double baseRisk = InpRiskPerTrade;
   if(InpUseDynRisk || InpUseVolTargetSqrt) {
      int hATRdyn = iATR(_Symbol, PERIOD_D1, InpATRDaysRisk);
      if(hATRdyn != INVALID_HANDLE) {
         double atrBuf[]; ArraySetAsSeries(atrBuf, true);
         if(CopyBuffer(hATRdyn, 0, 0, 1, atrBuf) > 0) {
            double atrPts = atrBuf[0] / _Point;
            if(atrPts > 0) {
               double ratio = MathMax(0.25, MathMin(4.0, InpATR_TargetPts / atrPts));
               double k = MathSqrt(ratio);
               baseRisk = InpRiskPerTrade * k;
               baseRisk = MathMax(InpVolTarget_MinScale * InpRiskPerTrade,
                                  MathMin(InpVolTarget_MaxScale * InpRiskPerTrade, baseRisk));
            }
         }
         IndicatorRelease(hATRdyn);
      }
   }

   // --- PeakDD soft cap override ---
   if(InpUsePeakDDGuard && InpPeakDD_SoftCap && g_peak_lock) {
      baseRisk = InpRiskMin;
   }

   // --- ZONA SALUDABLE (DD < 3.0%) ---
   // Riesgo plano. SIN multiplicador de recuperación (anti-martingale).
   if(ddPct < 3.0) {
       return MathMin(baseRisk, 1.5);  // Hard cap 1.5% per trade
   }

   // --- ZONA DE ALERTA (DD 3.0% - 5.0%) ---
   // Reducción gradual: de 100% a 50% del riesgo base
   if(ddPct < 5.0) {
       double alertRatio = 1.0 - 0.5 * ((ddPct - 3.0) / 2.0);  // Linear from 1.0 to 0.5
       return MathMax(InpMinRiskPct, baseRisk * alertRatio);
   }

   // --- ZONA DE DEFENSA (DD > 5.0%) ---
   double hardStopLevel = g_InitialBalance * (1.0 - InpMaxTotalDrawdownPct / 100.0);
   double distanceToDeath = currentEquity - hardStopLevel;

   // Si estamos a menos del 1% del balance de morir, cortar todo.
   if(distanceToDeath < g_InitialBalance * 0.01) return 0.0;

   // Tapering cuadrático (más agresivo al acercarse al límite)
   double defenseBuffer = g_InitialBalance * (InpMaxTotalDrawdownPct - 5.0) / 100.0;
   if(defenseBuffer <= 0) return InpMinRiskPct;
   double healthRatio = distanceToDeath / defenseBuffer;
   healthRatio = MathMax(0.0, MathMin(1.0, healthRatio));

   double defensiveRisk = baseRisk * healthRatio * healthRatio;  // Quadratic taper

   return MathMax(InpMinRiskPct, defensiveRisk);
}

// ==========================================================================
// [CÁLCULO DE LOTAJE "TRUTH TELLER" - USANDO MOTOR NATIVO]
// Soluciona el error de escala 100x en índices.
// ==========================================================================
double CalculateLotSize(double stopLossPoints, double riskPercentage)
{
   if(stopLossPoints <= 0 || riskPercentage <= 0) return 0.0;

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double riskMoney = balance * (riskPercentage / 100.0);
   
   // --- MÉTODO ROBUSTO: OrderCalcProfit ---
   // Le preguntamos al broker: "¿Cuánto dinero pierde 1.0 lote en esta distancia?"
   double entryPrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double stopPrice  = entryPrice - (stopLossPoints * _Point); // Simulación
   
   double profitOneLot = 0.0;
   // Esta función devuelve el beneficio/pérdida exacto en la moneda de la cuenta
   if(!OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, entryPrice, stopPrice, profitOneLot)) {
       // Fallback de emergencia si el tester no responde (raro)
       return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   }
   
   // profitOneLot será negativo (ej. -50.0 USD). Lo pasamos a positivo.
   double lossPerLot = MathAbs(profitOneLot);
   
   if(lossPerLot <= 0.00001) return 0.0; // Evitar división por cero
   
   // Regla de tres simple:
   // Si 1.0 lote pierde $50, ¿cuántos lotes necesito para perder $riskMoney?
   double rawLot = riskMoney / lossPerLot;
   
   // Normalización según reglas del broker
   double min_lot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double max_lot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step_lot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   // --- MODULE 2 FIX: REJECT if risk math says lot is too small ---
   // If calculated lot < min_lot, the account cannot afford proper risk for this stop distance.
   // Forcing min_lot would violate risk parameters. Better to skip the trade.
   if(rawLot < min_lot) {
      if(InpDebugMode) PrintFormat("[LOT CALC] REJECTED: rawLot=%.5f < min_lot=%.5f (stop too wide for risk budget)", rawLot, min_lot);
      return 0.0;  // Caller will skip the trade
   }

   double finalLot = rawLot;
   if(step_lot > 0) finalLot = MathFloor(rawLot / step_lot) * step_lot;

   if(finalLot < min_lot) finalLot = 0.0;  // Do not force min lot
   if(finalLot > max_lot) finalLot = max_lot;

   if(InpDebugMode) {
       PrintFormat("[LOT CALC] Risk=$%.2f | Dist=%.0f pts | 1.0 Lot Loss=$%.2f -> Lots=%.2f", 
                   riskMoney, stopLossPoints, lossPerLot, finalLot);
   }

   return finalLot;
}

// Para debug: devuelve el lote teórico (sin aplicar mínimo broker)
double GetTheoreticalLot(double stopLossPoints, double riskPercentage)
{
   if(stopLossPoints <= 0 || riskPercentage <= 0) return 0.0;
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(balance <= 0) return 0.0;
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) tickSize = _Point;
   double pointValue = tickValue * (_Point / tickSize);
   if(pointValue <= 0) pointValue = 1.0;
   double riskMoney = balance * (riskPercentage / 100.0);
   double lot = riskMoney / (stopLossPoints * pointValue);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step > 0) lot = MathFloor(lot / step) * step;
   return lot;
}

// Wrapper: usa Risk Tapering (GetEffectiveRiskPercent) en modo Prop Firm
double ComputeLots(double stopPts, double riskFactor=1.0)
{
   if(!InpUsePropFirmMode) {
      if(stopPts <= 0) return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double riskPercent = 0.3;
      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      double riskMoney = equity * (riskPercent / 100.0) * riskFactor;
      double tickVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double pointVal = (tickSize > 0) ? tickVal * (_Point / tickSize) : 1.0;
      if(pointVal < 1.0) pointVal = 1.0;
      double lots = (pointVal > 0) ? riskMoney / (stopPts * pointVal) : 0.0;
      lots = lots / 4.0;
      double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double minL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double maxL = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      if(step > 0) lots = MathFloor(lots / step) * step;
      return MathMax(minL, MathMin(lots, maxL));
   }
   
   // Prop Firm: riesgo efectivo con TAPERING (reduce al acercarse al 10% DD)
   double effectiveRisk = GetEffectiveRiskPercent() * riskFactor;
   if(effectiveRisk <= 0) return 0.0;
   return CalculateLotSize(stopPts, effectiveRisk);
}

//======================== FILTROS & SESGO ==========================
double VARangeWidth(){ return (DS.prevVAok? MathAbs(DS.prevVA.VAH-DS.prevVA.VAL):0.0); }
double IBRange(){ return (DS.IB_ready? MathAbs(DS.IB_high-DS.IB_low):0.0); }
bool NearPOC(double price){ return (DS.prevVAok && (MathAbs(price-DS.prevVA.POC) <= InpAvoidPOC_RadiusPoints*_Point)); }
bool SpreadOK()
{
   if(!SymbolInfoTick(_Symbol, g_tick)) return false;
   double sp_pts = (g_tick.ask - g_tick.bid) / _Point;

   // ventana GAP (la misma que usas para medir)
   bool inGapWindow = (InpUseGapEngine &&
                       TimeCurrent() >= DS.sessionStartDT - 60 &&
                       TimeCurrent() <= DS.sessionStartDT + InpGapWindowMinutes*60 + 120);

   double limit = InpMaxSpreadPoints;
   if(InpRelaxSpreadAtOpen && inGapWindow)
      limit *= InpSpreadOpenMultiplier;

   if(InpDebugMode && sp_pts > limit)
      PrintFormat("[%s] Filter State: Spread=%.1f pts > limit=%.1f%s",
                  TimeToString(TimeCurrent(), TIME_MINUTES|TIME_SECONDS),
                  sp_pts, limit, (inGapWindow?" (gap window)":""));

   return (sp_pts <= limit);
}

ENUM_BIAS SessionBias(){
  if(!DS.prevVAok) return BIAS_BALANCE;
  double openP=iOpen(_Symbol,PERIOD_M1,0);
  double tol=5.0*_Point;
  if(openP>DS.prevVA.VAH+tol || openP<DS.prevVA.VAL-tol) return BIAS_TREND;
  return BIAS_BALANCE;
}

//======================== EMA / TREND FILTER =======================
double EMAValue(int handle,int shift){
  if(handle==INVALID_HANDLE) return 0.0;
  double buf[]; ArraySetAsSeries(buf,true);
  if(CopyBuffer(handle,0,shift,1,buf)<=0) return 0.0;
  return buf[0];
}

// ==========================================================================
// [FILTRO DE TENDENCIA: MODO DE FLUJO LIBRE]
// Eliminamos la restricción de medias móviles. El precio MANDA.
// Solo filtramos si el mercado está literalmente muerto (ADX < 15).
// ==========================================================================
bool TrendOK(bool isLong) {
    // Si desactivaste el filtro en inputs, pasamos directo
    if(!InpUseTrendFilter) return true;

    // Solo chequeamos "signos vitales" del mercado (ADX)
    // Si hay movimiento (ADX > 15), operamos en CUALQUIER dirección.
    int hADX = iADX(_Symbol, PERIOD_M15, 14);
    if(hADX == INVALID_HANDLE) return true; // Si falla, operar igual
    
    double buf[1];
    if(CopyBuffer(hADX, 0, 0, 1, buf) <= 0) { IndicatorRelease(hADX); return true; }
    double adx = buf[0];
    IndicatorRelease(hADX);
    
    // Solo bloqueamos si el mercado está en coma absoluto
    if(adx < 15.0) return false; 

    return true; // ¡LUZ VERDE!
}

//======================== VOLUMEN RELATIVO =========================
double MedianDouble(double &a[]){
  int n = ArraySize(a);
  if(n <= 0) return 0.0;
  ArraySort(a);
  if((n & 1) == 1) return a[n/2];
  return 0.5 * (a[n/2 - 1] + a[n/2]);
}
bool VolumeOK_Breakout(double mult){
  MqlRates m1[]; ArraySetAsSeries(m1,true);
  if(CopyRates(_Symbol,PERIOD_M1,0,6,m1)<5) return true;
  double v5=0.0; for(int i=0;i<5;i++) v5 += (double)m1[i].tick_volume;

  MqlRates m5[]; ArraySetAsSeries(m5,true);
  int got=CopyRates(_Symbol,PERIOD_M5,1,25,m5);
  if(got<20) return true;
  double v[]; ArrayResize(v,20);
  for(int i=0;i<20;i++) v[i] = (double)m5[i].tick_volume;
  double med = MedianDouble(v);
  if(med<=0.0) return true;
  return (v5 >= mult * med);
}
bool VolumeOK_Retest(double mult){
  return VolumeOK_Breakout(mult);
}
bool IBNarrowGuard(){
  double ibPts = (IBRange()>0 ? IBRange()/_Point : 0.0);
  int h=iATR(_Symbol,PERIOD_H1,14); if(h==INVALID_HANDLE) return true;
  double b[]; ArraySetAsSeries(b,true);
  if(CopyBuffer(h,0,0,1,b)<=0){ IndicatorRelease(h); return true; }
  double atrH1 = b[0]; IndicatorRelease(h);
  if(atrH1<=0) return true;
  double atrPts = atrH1/_Point;
  return (ibPts >= 0.5*atrPts);
}

//======================== SEÑALES =================================
double ATR_M5(int period){ int h=iATR(_Symbol,PERIOD_M5,period); if(h==INVALID_HANDLE) return 0.0; double b[]; ArraySetAsSeries(b,true); if(CopyBuffer(h,0,0,1,b)<=0){ IndicatorRelease(h); return 0.0; } double v=b[0]; IndicatorRelease(h); return v; }

bool BreakoutSignal(bool &isLong, double &entryLevel)
{
  isLong = false;
  entryLevel = 0.0;

  if(!InpUseBreakoutStrat || !DS.IB_ready) return false;

  datetime now = TimeCurrent();
  if(now < DS.sessionStartDT + InpNoTradeFirstMinutes*60) return false;
  if(now > DS.sessionEndDT   - InpNoTradeLastMinutes*60)  return false;

  // umbral dinámico
  double atr = 0.0;
  int h = iATR(_Symbol, PERIOD_M1, 14);
  if(h!=INVALID_HANDLE){ double b[]; ArraySetAsSeries(b,true); if(CopyBuffer(h,0,0,1,b)>0) atr=b[0]; IndicatorRelease(h); }
  const double ibPts  = (IBRange()>0 ? IBRange()/_Point : 0.0);
  const double atrPts = (atr>0 ? atr/_Point : 0.0);
  const double dynPts = MathMax(InpMinBreakPts, MathMax(0.15*ibPts, 0.5*atrPts));
  const double beyond = dynPts * _Point;

  const double buyStopLevel  = DS.IB_high + beyond;
  const double sellStopLevel = DS.IB_low  - beyond;

  const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
  const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
  const double mid = (bid+ask)*0.5;

  const double prev = (DS.breakout_prevMid>0.0 ? DS.breakout_prevMid : mid);
  DS.breakout_prevMid = mid;

  const bool crossedUp   = (prev < buyStopLevel  && mid >= buyStopLevel);
  const bool crossedDown = (prev > sellStopLevel && mid <= sellStopLevel);
  if(crossedUp)   { DS.breakout_armedLong  = true;  DS.breakout_armLevelLong  = buyStopLevel;  }
  if(crossedDown) { DS.breakout_armedShort = true;  DS.breakout_armLevelShort = sellStopLevel; }

  // vela M1 cerrada (shift=1)
  const double c1 = iClose(_Symbol,PERIOD_M1,1);
  const double h1 = iHigh (_Symbol,PERIOD_M1,1);
  const double l1 = iLow  (_Symbol,PERIOD_M1,1);
  const double tolPts = MathMax(2.0, InpStopBufferPoints*1.0);

  if(DS.breakout_armedLong){
    const bool touched = (l1 <= DS.breakout_armLevelLong + tolPts*_Point);
    const bool reject  = (c1 >= DS.breakout_armLevelLong);
    if(touched && reject && TrendOK(true) && VolumeOK_Breakout(InpVolBreakMult)){
      isLong     = true;
      entryLevel = h1;
      DS.breakout_armedLong=false;
      return true;
    }
  }
  if(isLong) {
       // La vela ANTERIOR (2) ya debió cerrar por encima del nivel?
       // O usamos un filtro de fuerza: El cierre debe estar muy cerca del máximo (vela llena)
       double body = MathAbs(c1 - iOpen(_Symbol, PERIOD_M1, 1));
       double upperWick = h1 - c1;
       // Si la mecha superior es grande (> 40% del cuerpo), es rechazo. NO ENTRAR.
       if(upperWick > body * 0.4) return false; 
   }
   if(!isLong) { // Short
       double body = MathAbs(c1 - iOpen(_Symbol, PERIOD_M1, 1));
       double lowerWick = c1 - l1;
       // Si la mecha inferior es grande, es rechazo. NO ENTRAR.
       if(lowerWick > body * 0.4) return false;
   }
  if(DS.breakout_armedShort){
    const bool touched = (h1 >= DS.breakout_armLevelShort - tolPts*_Point);
    const bool reject  = (c1 <= DS.breakout_armLevelShort);
    if(touched && reject && TrendOK(false) && VolumeOK_Breakout(InpVolBreakMult)){
      isLong     = false;
      entryLevel = l1;
      DS.breakout_armedShort=false;
      return true;
    }
  }

  return false;
}


bool RetestSignal(bool &isLong)
{
  isLong = false;
  if(!InpUseRetestStrat || !DS.prevVAok) return false;

  datetime now = TimeCurrent();
  if(now < DS.sessionStartDT + InpNoTradeFirstMinutes*60) return false;
  if(now > DS.sessionEndDT   - InpNoTradeLastMinutes*60)  return false;
  if(now > DS.sessionEndDT   - InpLastEntryCutoffMin*60)  return false;

  const double vah = DS.prevVA.VAH;
  const double val = DS.prevVA.VAL;

  const double c0 = iClose(_Symbol,PERIOD_M1,0);
  const double h0 = iHigh (_Symbol,PERIOD_M1,0);
  const double l0 = iLow  (_Symbol,PERIOD_M1,0);

// --- dentro de RetestSignal(), deja todo igual excepto esto:
bool longSetup=false, shortSetup=false;
// Miró por arriba del VAH y falló => SHORT
if(c0 < vah && h0 >= vah) shortSetup = true;
// Miró por debajo del VAL y falló => LONG
if(c0 > val && l0 <= val) longSetup  = true;


  if(longSetup  && !TrendOK(true))  longSetup=false;
  if(shortSetup && !TrendOK(false)) shortSetup=false;
  if(longSetup  && !VolumeOK_Retest(InpVolRetestMult))  longSetup=false;
  if(shortSetup && !VolumeOK_Retest(InpVolRetestMult)) shortSetup=false;

  if(longSetup){ isLong=true;  return true; }
  if(shortSetup){isLong=false; return true; }
  return false;
}

bool FadeSignal(bool &isLong){
  if(!InpUseFadeStrat || !DS.prevVAok) return false;
  double vah=DS.prevVA.VAH, val=DS.prevVA.VAL;
  double mid=(SymbolInfoDouble(_Symbol,SYMBOL_BID)+SymbolInfoDouble(_Symbol,SYMBOL_ASK))*0.5;
  double edge=InpMinBreakPts*_Point;
  if(mid<=vah && mid>=val){
    if((vah-mid)<=edge){ if(!TrendOK(false)) return false;  isLong=false; return true; }
    if((mid-val)<=edge){ if(!TrendOK(true))  return false;  isLong=true;  return true; }
  }
  return false;
}

// Señal FADE basada en rechazo M1 en el borde del VA previo + stopping volume
bool FadeSignalEx(bool &isLong, double &entryLevel)
{
   isLong = false;
   entryLevel = 0.0;

   if(!InpUseFadeStrat || !DS.prevVAok)
      return false;

   datetime now = TimeCurrent();

   // Ventana RTH temprana (opcional)
   if(InpFade_OnlyRTHWindow){
      if(now < DS.sessionStartDT) return false;
      if(now > DS.sessionStartDT + InpFade_RTHWindowMinutes * 60) return false;
   }

   // Respeta márgenes de entrada/salida
   if(now < DS.sessionStartDT + InpNoTradeFirstMinutes*60) return false;
   if(now > DS.sessionEndDT   - InpNoTradeLastMinutes*60)  return false;

   // --- Filtro de días (Mar-Mié-Jue) robusto ---
   if(InpGateFade_TueThuOnly)
     {
       MqlDateTime __dt__;
       TimeToStruct(now, __dt__);
       int __wd__ = __dt__.day_of_week;   // 0=Dom ... 6=Sáb
       if(!(__wd__==2 || __wd__==3 || __wd__==4))
          return false;
     }

   const double vah = DS.prevVA.VAH;
   const double val = DS.prevVA.VAL;
   const double tol = InpFade_TouchTolPts * _Point;

   // Vela de rechazo = M1 cerrada (shift=1)
   double o1 = iOpen (_Symbol, PERIOD_M1, 1);
   double c1 = iClose(_Symbol, PERIOD_M1, 1);
   double h1 = iHigh (_Symbol, PERIOD_M1, 1);
   double l1 = iLow  (_Symbol, PERIOD_M1, 1);

   bool touchedUp            = (h1 >= vah - tol);
   bool closedInsideFromUp   = (c1 <= vah); // cerró dentro/abajo del VAH
   bool touchedDown          = (l1 <= val + tol);
   bool closedInsideFromDown = (c1 >= val); // cerró dentro/arriba del VAL

   // Confirmación de volumen de parada
   if(!FadeStoppingVolumeOK(InpFade_StopVolMult))
      return false;

   // Rechazo arriba (short)
   if(touchedUp && (!InpFade_RequireM1Rejection || closedInsideFromUp)){
      if(FadeDeltaOK(true) && TrendOK(false)){
         isLong = false;
         g_fadeRejHigh = h1;
         g_fadeRejLow  = l1;
         entryLevel = l1 - InpFade_EntryBufferPts * _Point; // buffer bajo el mínimo de rechazo
         return true;
      }
   }

   // Rechazo abajo (long)
   if(touchedDown && (!InpFade_RequireM1Rejection || closedInsideFromDown)){
      if(FadeDeltaOK(false) && TrendOK(true)){
         isLong = true;
         g_fadeRejHigh = h1;
         g_fadeRejLow  = l1;
         entryLevel = h1 + InpFade_EntryBufferPts * _Point; // buffer sobre el máximo de rechazo
         return true;
      }
   }

   return false;
}

// ==========================================================================
// [ESTRATEGIA INSTITUCIONAL: REGLA DEL 80% (DALTON)]
// Setup:
// 1. Abrimos FUERA del Área de Valor Previa (VA).
// 2. Reingresamos al VA.
// 3. Aceptación (2 cierres de M30 dentro o movimiento fuerte).
// Target: El otro extremo del VA.
// Stop: Justo fuera del extremo por donde entramos.
// ==========================================================================
bool Strategy_80PercentRule(bool &isLong, double &entryLevel, double &stopLevel, double &takeProfit)
{
   if(!DS.prevVAok) return false; // Necesitamos el perfil de ayer

   // Datos de ayer
   double vah = DS.prevVA.VAH;
   double val = DS.prevVA.VAL;
   
   // Datos de hoy (Apertura)
   double openToday = iOpen(_Symbol, PERIOD_D1, 0);
   double currentPrice = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / 2.0;

   // 1. Verificar si abrimos FUERA del Valor
   bool openAbove = (openToday > vah);
   bool openBelow = (openToday < val);
   
   if(!openAbove && !openBelow) return false; // Abrimos dentro, regla no aplica

   // 2. Verificar Reingreso (El precio actual está DENTRO del valor)
   bool insideValue = (currentPrice < vah && currentPrice > val);
   if(!insideValue) return false;

   // 3. SEÑAL DE VENTA (Abrimos arriba, reingresamos abajo)
   // Buscamos ir hasta el VAL (Value Area Low)
   if(openAbove) {
      isLong = false;
      entryLevel = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      stopLevel  = vah + (InpStopBufferPoints * 5 * _Point); // Stop corto: volver a salir del VA
      takeProfit = val; // Target: El otro lado del área
      
      // Filtro de confirmación: Vela M15 bajista cerrando dentro
      if(iClose(_Symbol, PERIOD_M15, 1) < iOpen(_Symbol, PERIOD_M15, 1)) return true;
   }

   // 4. SEÑAL DE COMPRA (Abrimos abajo, reingresamos arriba)
   // Buscamos ir hasta el VAH (Value Area High)
   if(openBelow) {
      isLong = true;
      entryLevel = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      stopLevel  = val - (InpStopBufferPoints * 5 * _Point); // Stop corto
      takeProfit = vah; // Target: El otro lado
      
      // Filtro de confirmación
      if(iClose(_Symbol, PERIOD_M15, 1) > iOpen(_Symbol, PERIOD_M15, 1)) return true;
   }

   return false;
}

// ==========================================================================
// [ESTRATEGIA: FALLO DE SUBASTA EN EXTREMOS]
// Operar reversión SOLO si vemos rechazo claro en High/Low de ayer.
// ==========================================================================
// ==========================================================================
// [MODULE 4: FAILED AUCTION — ATR-BASED STRUCTURAL STOPS]
// Stop = extreme wick + ATR(M5) * liquidity buffer (not fixed 20 pts)
// Reject if stop distance > 3.0 ATR D1 (too wide = bad setup)
// ==========================================================================
bool Strategy_FailedAuction(bool &isLong, double &entryLevel, double &stopLevel)
{
   double yHigh = iHigh(_Symbol, PERIOD_D1, 1);
   double yLow  = iLow(_Symbol, PERIOD_D1, 1);

   double high0 = iHigh(_Symbol, PERIOD_D1, 0);
   double low0  = iLow(_Symbol, PERIOD_D1, 0);
   double close1 = iClose(_Symbol, PERIOD_M5, 1);

   // ATR M5 for structural stop buffer
   double atrM5 = ATR_M5(14);
   if(atrM5 <= 0) return false;
   double stopBuffer = atrM5 * InpLiquiditySweepATR;  // Uses existing input (default 0.8)

   // ATR D1 for maximum stop distance validation
   double atrD1 = 0;
   int hd = iATR(_Symbol, PERIOD_D1, 20);
   if(hd != INVALID_HANDLE) {
      double bd[]; ArraySetAsSeries(bd, true);
      if(CopyBuffer(hd, 0, 0, 1, bd) > 0) atrD1 = bd[0];
      IndicatorRelease(hd);
   }

   // --- FALLO ALCISTA (Look above and fail) ---
   if(high0 > yHigh && close1 < yHigh) {
       double wickSize = high0 - close1;
       if(wickSize > 50 * _Point) {
           isLong = false;
           entryLevel = SymbolInfoDouble(_Symbol, SYMBOL_BID);
           stopLevel  = high0 + stopBuffer;  // ATR-based buffer beyond the wick

           // MODULE 4: Reject if stop is too wide (> 3.0 ATR D1)
           double stopDist = MathAbs(entryLevel - stopLevel);
           if(atrD1 > 0 && stopDist > 3.0 * atrD1) return false;

           return true;
       }
   }

   // --- FALLO BAJISTA (Look below and fail) ---
   if(low0 < yLow && close1 > yLow) {
       double wickSize = close1 - low0;
       if(wickSize > 50 * _Point) {
           isLong = true;
           entryLevel = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
           stopLevel  = low0 - stopBuffer;  // ATR-based buffer beyond the wick

           // MODULE 4: Reject if stop is too wide (> 3.0 ATR D1)
           double stopDist = MathAbs(entryLevel - stopLevel);
           if(atrD1 > 0 && stopDist > 3.0 * atrD1) return false;

           return true;
       }
   }

   return false;
}

//======================== SEÑALES (NUEVAS) =================================

// ESTRATEGIA 3: Ruptura Directa del Balance Inicial (Momentum)
bool IB_DirectBreakoutSignal(bool &isLong)
{
  isLong = false;
  if(!InpUseIB_DirectBreakout || !DS.IB_ready) return false;

  if(TimeCurrent() < DS.IB_endDT) return false;

  const double c0 = iClose(_Symbol, PERIOD_M1, 0);
  const double o0 = iOpen(_Symbol, PERIOD_M1, 0);

  bool breakUp   = c0 > DS.IB_high && o0 <= DS.IB_high;
  bool breakDown = c0 < DS.IB_low && o0 >= DS.IB_low;

  if(!breakUp && !breakDown) return false;

  MqlRates ratesM1[];
  if(CopyRates(_Symbol, PERIOD_M1, 1, 20, ratesM1) < 20) return false;

  double avgVol = 0;
  for(int i=0; i<20; i++) avgVol += (double)ratesM1[i].tick_volume;
  avgVol /= 20.0;

  long currentVol = (long)iVolume(_Symbol, PERIOD_M1, 0);
  if(currentVol < avgVol * 1.5) return false;

  if(breakUp) {
    if(!TrendOK(true)) return false;
    isLong = true;
    return true;
  }
  if(breakDown) {
    if(!TrendOK(false)) return false;
    isLong = false;
    return true;
  }

  return false;
}

// ====== GAP: medición de métricas (se llama al inicio de RTH) ======
bool CalcGapMetricsUS500(GapState &gs){
  gs.ready=false;
  datetime rthOpen = DS.sessionStartDT;
  datetime yOpen   = rthOpen - 86400;
  datetime yClose  = DS.sessionEndDT - 86400;

  // Rango RTH previo (M1)
  MqlRates m1prev[]; ArraySetAsSeries(m1prev,true);
  int gotPrev = CopyRates(_Symbol, PERIOD_M1, yOpen, yClose, m1prev);
  if(gotPrev<=0) return false;
  double hPrev=-DBL_MAX, lPrev=DBL_MAX;
  for(int i=0;i<gotPrev;i++){ if(m1prev[i].high>hPrev) hPrev=m1prev[i].high; if(m1prev[i].low<lPrev) lPrev=m1prev[i].low; }
  double cPrev = m1prev[0].close; // series=true ? [0] más reciente

  // Apertura hoy (0-5 min)
  MqlRates m1cur[]; ArraySetAsSeries(m1cur,true);
  int gotCur = CopyRates(_Symbol, PERIOD_M1, rthOpen, rthOpen+5*60, m1cur);
  if(gotCur<=0) return false;
  double oToday = m1cur[gotCur-1].open; // barra más antigua del bloque 0-5m

  // ATR D1(20)
  hATR=iATR(_Symbol,PERIOD_D1,20); if(hATR==INVALID_HANDLE) return false;
  double atrb[]; ArraySetAsSeries(atrb,true);
  if(CopyBuffer(hATR,0,0,1,atrb)<=0){ IndicatorRelease(hATR); return false; }
  double atr=atrb[0]; IndicatorRelease(hATR);
  if(atr<=0) return false;

  // Volumen 0-5m vs mediana 20×M5 previas
  double v05=0.0; for(int k=0;k<gotCur;k++) v05 += (double)m1cur[k].tick_volume;
  MqlRates m5hist[]; ArraySetAsSeries(m5hist,true);
  int got5 = CopyRates(_Symbol, PERIOD_M5, rthOpen-20*60*60, rthOpen, m5hist);
  double vmed = 1.0;
  if(got5>=20){
    int n=MathMin(20,got5);
    double v[]; ArrayResize(v,n); // dinámico, no estático
    for(int i=0;i<n;i++) v[i]=(double)m5hist[i].tick_volume;
    ArraySort(v);
    vmed = ((n & 1) == 1) ? v[n/2] : 0.5*(v[n/2 - 1] + v[n/2]);
  }else{
    vmed = v05;
  }

  double gapPts = MathAbs(oToday-cPrev)/_Point;
  double gapATR = (atr>0? (MathAbs(oToday-cPrev)/atr) : 0.0);
  int dir = (oToday>cPrev? +1 : (oToday<cPrev? -1:0));
  bool full = (oToday>hPrev || oToday<lPrev);
  double volMult = (vmed>0? v05/vmed : 1.0);

  gs.openRTH=oToday; gs.closePrev=cPrev;
  gs.highPrev=hPrev; gs.lowPrev=lPrev;
  gs.gapPts=gapPts;  gs.gapATR=gapATR;
  gs.dir=dir;        gs.fullGap=full;
  gs.volOpenMult=volMult;
  gs.measuredAt=TimeCurrent();
  gs.ready=true;
  return true;
}

// ====== GAP: partial/small gap ? fade (fill) ======
bool GapFadeSignalUS500(bool &isLong)
{
  isLong=false;
  if(!InpUseGapEngine || !InpUseGapFade || !GS.ready) return false;
  if(TimeCurrent() > DS.sessionStartDT + InpGapWindowMinutes*60) return false;
 if(GS.dir > 0) return false;
 
  bool small   = (GS.gapATR <= InpGapATR_FadeMax);
  bool lowV    = (GS.volOpenMult <  InpVolOpen_FadeMax);
  bool partial = !GS.fullGap;
  if(!(small && lowV && partial)) return false;

  // rechazo: tiempo en contra del gap
  double fracAbove=0.0; bool timeReject=false;
  if(TimeAboveBelowOpenN(InpOpenAcceptMinutes, fracAbove)){
    double need = InpOpenAcceptTimeFrac;
    timeReject = (GS.dir>0 ? ((1.0-fracAbove)>=need) : (fracAbove>=need));
  }

  // rechazo: POC temprano en el lado opuesto al gap
  double pocEarly=0.0; bool pocReject=false;
  if(EarlyIntradayPOC(InpEarlyProfileMinutes, pocEarly)){
    pocReject = (GS.dir>0 ? (pocEarly <= GS.openRTH) : (pocEarly >= GS.openRTH));
  }

  if(!(timeReject && pocReject)) return false;

  // vela de giro "razonable" (simple)
  double h1=iHigh(_Symbol,PERIOD_M1,1), l1=iLow(_Symbol,PERIOD_M1,1);
  double o1=iOpen(_Symbol,PERIOD_M1,1), c1=iClose(_Symbol,PERIOD_M1,1);
  bool rejectCandle = (GS.dir>0 ? (c1<o1 && h1>GS.openRTH && c1<=GS.openRTH)   // gap up ? vela bajista que cierra bajo open
                                  : (c1>o1 && l1<GS.openRTH && c1>=GS.openRTH)); // gap down ? vela alcista que cierra sobre open
  if(!rejectCandle) return false;

  // dirección del fade: contra el gap
  isLong = (GS.dir<0);
  return true;
}


// ====== GAP: full/large gap + alto vol ? continuación ======
bool GapContSignalUS500(bool &isLong)
{
  isLong=false;
  if(!InpUseGapEngine || !InpUseGapCont || !GS.ready) return false;
  if(TimeCurrent() > DS.sessionStartDT + InpGapWindowMinutes*60) return false;
  if(GS.dir==0) return false;

  // tamaño/volumen del gap
  bool sizeOK = (GS.gapATR >= InpGapATR_ContMin) || GS.fullGap;
  bool volOK  = (GS.volOpenMult >= InpVolOpen_ContMin);

  // aceptación: tiempo del lado del gap
  double fracAbove=0.0; bool timeOK=false;
  if(TimeAboveBelowOpenN(InpOpenAcceptMinutes, fracAbove)){
    double need = InpOpenAcceptTimeFrac;
    timeOK = (GS.dir>0 ? (fracAbove>=need) : ((1.0-fracAbove)>=need));
  }

  // aceptación: POC temprano del lado del gap
  double pocEarly=0.0; bool pocOK=false;
  if(EarlyIntradayPOC(InpEarlyProfileMinutes, pocEarly)){
    pocOK = (GS.dir>0 ? (pocEarly >= GS.openRTH) : (pocEarly <= GS.openRTH));
  }

  if(!(sizeOK && volOK && timeOK && pocOK)) return false;

  // vela de aceptación simple
  double c0=iClose(_Symbol,PERIOD_M1,0), o0=iOpen(_Symbol,PERIOD_M1,0);
  bool accept = (GS.dir>0 ? (c0>=MathMax(o0,GS.openRTH)) : (c0<=MathMin(o0,GS.openRTH)));
  if(!accept) return false;

  if(!TrendOK(GS.dir>0)) return false;

  isLong = (GS.dir>0);
  return true;
}

string MakeComment(const string strat, const string extra=""){
  return (extra=="" ? strat : strat+"|"+extra);
}

// Ejemplos:
string cFADE  = MakeComment("FADE","VAL-reject");
string cBORET = MakeComment("BO_RET","IBBreak-RT");


// ==========================================================================
// [MEJORA 1: GOBERNADOR BASADO EN VALOR (DALTON LOGIC)]
// ==========================================================================
void UpdateSessionThesis() {
    if(!InpUseThesisEngine) { g_SessionThesis = THESIS_TREND_INITIATIVE; return; }
    
    // Si no tenemos perfil previo o IB, esperar
    if(!DS.prevVAok || !DS.IB_ready) { g_SessionThesis = THESIS_WAITING; return; }

    // 1. Dónde abrió el mercado hoy en relación al Valor de Ayer (Contexto)
    double openPrice = DS.ON_open; // Usamos la apertura real de la sesión o del Overnight
    if(openPrice == 0) openPrice = iOpen(_Symbol, PERIOD_D1, 0);

    bool openInValue  = (openPrice >= DS.prevVA.VAL && openPrice <= DS.prevVA.VAH);
    bool openOutRange = (openPrice > DS.prevVA.HVN * 1.01 || openPrice < DS.prevVA.HVN * 0.99); // Simplificación de Rango

    // 2. Definir Tesis según Dalton
    if(openInValue) {
        // APERTURA EN BALANCE: El mercado está feliz con los precios. 
        // Esperamos rotación. Los Breakouts tienen 70% de fallo.
        g_SessionThesis = THESIS_ROTATION_RESPONSIVE;
    } 
    else {
        // APERTURA EN DESEQUILIBRIO: El mercado busca nuevo valor.
        // Aquí es donde los Breakouts y Open Drives funcionan.
        g_SessionThesis = THESIS_TREND_INITIATIVE;
    }

    // 3. Filtro de "Mercado Sucio" (Choppy)
    // Si el IB es demasiado estrecho (menos del 30% del ATR), es un día peligroso.
    double atr = ATR_M5(14);
    if(IBRange() < 0.3 * (atr/_Point)) {
         g_SessionThesis = THESIS_NEUTRAL_UNCERTAIN;
    }
}

// ==========================================================================
// [ESTRATEGIA BLINDADA: EL FILTRO DE ORO (SMA 200)]
// Solo operar A FAVOR de la tendencia mayor.
// ==========================================================================
// ==========================================================================
// [MODULE 3: UNIFIED STRATEGY GATE]
// - SMA 200 directional bias (does NOT override InpStat_LongOnly)
// - Session thesis gating
// - Regime permission gating
// - Strategy-type filtering
// ==========================================================================
bool StrategyAllowed(SETUP_TYPE st) {
    // 0. SESSION THESIS GATE: If uncertain/waiting, only allow fade at reduced risk
    if(g_SessionThesis == THESIS_WAITING) return false;  // No data yet, no trades
    if(g_SessionThesis == THESIS_NEUTRAL_UNCERTAIN) {
        // Only fade/retest allowed in choppy markets, at reduced risk (handled by riskFactor)
        if(st != ST_FADE && st != ST_RETEST) return false;
    }

    // 1. SMA 200 DIRECTIONAL BIAS (read-only, does not mutate g_Perms)
    int hMA = iMA(_Symbol, PERIOD_D1, 200, 0, MODE_SMA, PRICE_CLOSE);
    bool isBullMarket = true;  // default: allow
    if(hMA != INVALID_HANDLE) {
        double buf[1];
        if(CopyBuffer(hMA, 0, 0, 1, buf) > 0) {
            double sma200 = buf[0];
            double currentPrice = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) * 0.5;
            isBullMarket = (currentPrice > sma200);
        }
        IndicatorRelease(hMA);
    }

    // 2. RESPECT InpStat_LongOnly — this is the master switch, never overridden
    // (g_Perms.allowShort is set to false in ScanForSignals_Complete if LongOnly=true)

    // 3. SMA 200 bias: in bear market, block breakout/continuation longs (but allow fades)
    if(!isBullMarket) {
        // Block aggressive trend-following strategies in bear macro
        if(st == ST_BREAK || st == ST_IB_DIRECT_BREAK || st == ST_OPEN_DRIVE || st == ST_GAP_CONT) {
            return false;
        }
    }

    // 4. REGIME-BASED STRATEGY SELECTION
    if(g_SessionThesis == THESIS_ROTATION_RESPONSIVE) {
        // In rotation: block breakouts (70% failure rate per Dalton)
        if(st == ST_BREAK || st == ST_IB_DIRECT_BREAK || st == ST_OPEN_DRIVE || st == ST_GAP_CONT) {
            return false;
        }
    }
    if(g_SessionThesis == THESIS_TREND_INITIATIVE) {
        // In trend: allow all strategies that pass SMA filter
        // Fades are riskier in trend days but not blocked (SL management handles risk)
    }

    // 5. Daily Range Exhaustion: block new momentum trades if range is consumed
    if(DailyRangeExhausted()) {
        if(st == ST_BREAK || st == ST_IB_DIRECT_BREAK || st == ST_OPEN_DRIVE || st == ST_GAP_CONT) {
            return false;
        }
    }

    return true;  // Default: allow
}

//======================== SL / TP INICIAL ==========================
double GetATRbufferPoints(){
  if(hATR_D1==INVALID_HANDLE) return 0.0;
  double buf[]; ArraySetAsSeries(buf,true);
  if(CopyBuffer(hATR_D1,0,0,1,buf)<=0) return 0.0;
  return buf[0]*0.35;
}

// [CORRECCIÓN 2: ComputeInitialSLTP LIMPIA]
void ComputeInitialSLTP(bool isLong, double entry, double &SL, double &TP, double rrTarget) {
    double atr = ATR_M5(14);
    // Corrección: Usar un valor por defecto si el ATR es 0
    double liquidityBuffer = (atr > 0) ? (atr * InpLiquiditySweepATR) : (100 * _Point);
    
    // 1. Definir Candidatos de Estructura
    double candidates[];
    int count = 0;
    
    // Redimensionar array para candidatos potenciales
    ArrayResize(candidates, 20); 

    if(DS.prevVAok) {
       candidates[count++] = DS.prevVA.POC; 
       candidates[count++] = DS.prevVA.VAH; 
       candidates[count++] = DS.prevVA.VAL; 
       candidates[count++] = DS.prevVA.LVN; 
    }
    if(DS.ON_ready) {
       candidates[count++] = DS.ON_high;
       candidates[count++] = DS.ON_low;
    }
    
    // 2. Buscar nivel protector
    double bestLevel = 0.0;
    double minRiskPts = 80 * _Point; 
    
    double closestDist = DBL_MAX;

    if(isLong) {
       for(int i=0; i<count; i++) {
          if(candidates[i] < entry - minRiskPts) { 
              double dist = entry - candidates[i];
              if(dist < closestDist) { closestDist = dist; bestLevel = candidates[i]; }
          }
       }
    } else { // Short
       for(int i=0; i<count; i++) {
          if(candidates[i] > entry + minRiskPts) { 
              double dist = candidates[i] - entry;
              if(dist < closestDist) { closestDist = dist; bestLevel = candidates[i]; }
          }
       }
    }

    // 3. APLICACIÓN DEL BUFFER DE BARRIDO
    if(bestLevel != 0.0) {
        SL = isLong ? (bestLevel - liquidityBuffer) : (bestLevel + liquidityBuffer);
    } else {
        // Fallback robusto (2.5 ATR)
        double volatilityStop = (atr > 0) ? (atr * 2.5) : (300 * _Point);
        SL = isLong ? (entry - volatilityStop) : (entry + volatilityStop);
    }
    
 // 4. MODULE 4: USE THE rrTarget PARAMETER — no hardcoded override
   double risk = MathAbs(entry - SL);
   if(risk < _Point) risk = 50 * _Point; // Protección

   // Validate max SL: reject if stop > 3.0 ATR D1
   if(atr > 0) {
      double atrD1val = 0;
      int hd = iATR(_Symbol, PERIOD_D1, 20);
      if(hd != INVALID_HANDLE) {
         double bd[]; ArraySetAsSeries(bd, true);
         if(CopyBuffer(hd, 0, 0, 1, bd) > 0) atrD1val = bd[0];
         IndicatorRelease(hd);
      }
      if(atrD1val > 0 && risk > 3.0 * atrD1val) {
         // Clamp SL to 3.0 ATR D1 max
         risk = 3.0 * atrD1val;
         SL = isLong ? (entry - risk) : (entry + risk);
      }
   }

   // Use the rrTarget passed by each strategy (not a hardcoded 3.0)
   double effectiveRR = MathMax(1.5, rrTarget);  // Floor at 1.5 R:R minimum

   TP = isLong ? (entry + risk * effectiveRR) : (entry - risk * effectiveRR);

   SL = NormalizeDouble(SL, _Digits);
   TP = NormalizeDouble(TP, _Digits);
}

// ==========================================================================
// [PROP FIRM RISK MANAGEMENT: CONTROL DE DRAWDOWN DIARIO]
// ==========================================================================
void UpdateDailyStartBalance()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int currentDayOfYear = dt.day_of_year;
   
   // Si cambió el día del servidor, actualizar balance inicial del día
   if(currentDayOfYear != g_CurrentDayOfYear) {
      g_DailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      g_CurrentDayOfYear = currentDayOfYear;
      g_DailyLossLimitHit = false;
      g_PeakDailyEquity = g_DailyStartBalance;
      g_DailyProfitProtectorActive = false;
      
      if(InpDebugMode) {
         PrintFormat("[RISK] Nuevo día detectado. Balance inicio del día: %.2f", g_DailyStartBalance);
      }
      Journal(StringFormat("Daily Reset: Balance=%.2f DayOfYear=%d", g_DailyStartBalance, currentDayOfYear));
   }
}

// ==========================================================================
// [REVENGE TRADING: Cooldown tras Stop Loss]
// ==========================================================================
bool IsInLossCooldown()
{
   if(!InpUsePropFirmMode || DS.lastLossTime <= 0) return false;
   int cooldownSeconds = InpLossCooldownMinutes * 60;
   if((TimeCurrent() - DS.lastLossTime) < cooldownSeconds) return true;
   return false;
}

bool CheckDailyLoss()
{
   if(!InpUsePropFirmMode) return true;
   
   UpdateDailyStartBalance();
   
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double dailyLoss = g_DailyStartBalance - currentEquity;
   double dailyLossPct = (g_DailyStartBalance > 0) ? (dailyLoss / g_DailyStartBalance) * 100.0 : 0.0;
   
   // Equidad por debajo de la cual el día ya violó el límite (cierre de emergencia)
   double dailyLimitEquity = g_DailyStartBalance * (1.0 - InpDailyBreakerPct / 100.0);
   
   // CIERRE FORZOSO DE EMERGENCIA: Si hay posiciones y la equidad cae bajo el límite diario, cerrar YA (no esperar al SL)
   if(PositionsTotal() > 0 && currentEquity <= dailyLimitEquity) {
      Print("========================================");
      Print(">>> EMERGENCY: Equity below daily limit while in position - CLOSING ALL <<<");
      PrintFormat("Daily Start: %.2f | Current Equity: %.2f | Daily Limit Equity: %.2f", 
                  g_DailyStartBalance, currentEquity, dailyLimitEquity);
      Print("========================================");
      Journal(StringFormat("EMERGENCY_CLOSE: Equity=%.2f <= Limit=%.2f", currentEquity, dailyLimitEquity));
      CloseAllPositions();
      CancelAllPendingOrders();
      g_DailyLossLimitHit = true;
      DS.hardStopped = true;
      return false;
   }
   
   if(g_DailyLossLimitHit) {
      if(InpDebugMode) Print("[RISK] Daily loss limit already hit. Trading blocked.");
      return false;
   }
   
   // LÍMITE DIARIO ESTRICTO (Daily Breaker): 3%
   double dailyBreakerPct = InpDailyBreakerPct;
   if(dailyLossPct >= dailyBreakerPct) {
      g_DailyLossLimitHit = true;
      
      Print("========================================");
      Print(">>> DAILY BREAKER HIT (3%) <<<");
      PrintFormat("Daily Start Balance: %.2f", g_DailyStartBalance);
      PrintFormat("Current Equity: %.2f", currentEquity);
      PrintFormat("Daily Loss: %.2f (%.2f%%)", dailyLoss, dailyLossPct);
      PrintFormat("Limit: %.2f%% - No trading until next day", dailyBreakerPct);
      Print("========================================");
      
      Journal(StringFormat("DAILY_BREAKER: Start=%.2f Equity=%.2f Loss=%.2f (%.2f%%)",
                           g_DailyStartBalance, currentEquity, dailyLoss, dailyLossPct));
      
      CloseAllPositions();
      CancelAllPendingOrders();
      DS.hardStopped = true;
      return false;
   }
   
   if(dailyLossPct >= InpMaxDailyLossPct) {
      g_DailyLossLimitHit = true;
      Print(">>> DAILY LOSS LIMIT (backup) HIT: ", DoubleToString(dailyLossPct, 2), "%");
      Journal(StringFormat("DAILY_LOSS_LIMIT: %.2f%%", dailyLossPct));
      CloseAllPositions();
      CancelAllPendingOrders();
      DS.hardStopped = true;
      return false;
   }
   
   return true;
}

// ==========================================================================
// [PROP FIRM RISK MANAGEMENT: CONTROL DE DRAWDOWN TOTAL]
// ==========================================================================
bool CheckMaxDrawdown()
{
   if(!InpUsePropFirmMode) return true;
   if(g_TotalDrawdownLimitHit) return false; // Hard Stop permanente ya activado
   
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   
   // Verificar si la equidad cayó por debajo del 90% del balance inicial (10% DD)
   double maxAllowedEquity = g_InitialBalance * (1.0 - InpMaxTotalDrawdownPct / 100.0);
   
   if(currentEquity < maxAllowedEquity) {
      g_TotalDrawdownLimitHit = true;
      
      Print("========================================");
      Print(">>> MAX DRAWDOWN LIMIT HIT (HARD STOP) <<<");
      PrintFormat("Initial Balance: %.2f", g_InitialBalance);
      PrintFormat("Current Equity: %.2f", currentEquity);
      PrintFormat("Max Allowed Equity: %.2f", maxAllowedEquity);
      PrintFormat("Drawdown: %.2f%%", InpMaxTotalDrawdownPct);
      Print("EA STOPPED PERMANENTLY");
      Print("========================================");
      
      Journal(StringFormat("MAX_DRAWDOWN_HARD_STOP: Initial=%.2f Equity=%.2f DD=%.2f%%",
                           g_InitialBalance, currentEquity, InpMaxTotalDrawdownPct));
      
      // Cerrar todo y detener permanentemente
      CloseAllPositions();
      CancelAllPendingOrders();
      DS.hardStopped = true;
      
      return false;
   }
   
   return true;
}

// ==========================================================================
// [HELPERS: CERRAR POSICIONES Y ÓRDENES]
// ==========================================================================
void CloseAllPositions()
{
   int closed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--) {
      ulong ticket = PositionGetTicket(i);
      if(ticket > 0) {
         if(PositionSelectByTicket(ticket)) {
            string sym = PositionGetString(POSITION_SYMBOL);
            if(trade.PositionClose(sym)) {
               closed++;
               if(InpDebugMode) PrintFormat("[RISK] Position closed: %s", sym);
            }
         }
      }
   }
   if(closed > 0) {
      PrintFormat("[RISK] Closed %d position(s)", closed);
      Journal(StringFormat("CloseAllPositions: %d closed", closed));
   }
}

void CancelAllPendingOrders()
{
   int cancelled = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--) {
      ulong ticket = OrderGetTicket(i);
      if(ticket > 0) {
         if(OrderSelect(ticket)) {
            string sym = OrderGetString(ORDER_SYMBOL);
            if((long)OrderGetInteger(ORDER_MAGIC) == (long)InpMagic) {
               if(trade.OrderDelete(ticket)) {
                  cancelled++;
                  if(InpDebugMode) PrintFormat("[RISK] Order cancelled: %s", sym);
               }
            }
         }
      }
   }
   if(cancelled > 0) {
      PrintFormat("[RISK] Cancelled %d pending order(s)", cancelled);
      Journal(StringFormat("CancelAllPendingOrders: %d cancelled", cancelled));
   }
}

// ==========================================================================
// [PROTECTOR DE GANANCIAS DIARIAS - "No terminar el día en rojo"]
// ==========================================================================
bool CheckDailyProfitProtector()
{
   if(!InpUsePropFirmMode || g_DailyStartBalance <= 0) return true;
   
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   
   // Actualizar pico de equidad del día (cuando hay posiciones o tras cerrar)
   if(currentEquity > g_PeakDailyEquity) g_PeakDailyEquity = currentEquity;
   
   double dailyGain = g_PeakDailyEquity - g_DailyStartBalance;
   double dailyGainPct = (g_DailyStartBalance > 0) ? (dailyGain / g_DailyStartBalance) * 100.0 : 0.0;
   
   // Activar protector cuando ganancia del día >= trigger (ej. 2%)
   if(dailyGainPct >= InpDailyProfitTriggerPct) {
      if(!g_DailyProfitProtectorActive) {
         g_DailyProfitProtectorActive = true;
         if(InpDebugMode) PrintFormat("[PROFIT PROTECTOR] Activated at +%.2f%% daily", dailyGainPct);
         Journal(StringFormat("DailyProfitProtector ON: PeakEquity=%.2f Gain=%.2f%%", g_PeakDailyEquity, dailyGainPct));
      }
   }
   
   if(!g_DailyProfitProtectorActive) return true;
   
   // Si devolvimos el 50% (o lo configurado) de las ganancias del día -> cerrar todo y apagar
   double givebackThreshold = g_PeakDailyEquity - (dailyGain * InpDailyGivebackFrac);
   if(currentEquity <= givebackThreshold && dailyGain > 0) {
      Print("========================================");
      Print(">>> DAILY PROFIT PROTECTOR: Giveback limit hit <<<");
      PrintFormat("Peak Daily Equity: %.2f", g_PeakDailyEquity);
      PrintFormat("Current Equity: %.2f (gave back %.0f%% of gains)", currentEquity, InpDailyGivebackFrac*100.0);
      Print("Closing all - No trading until tomorrow.");
      Print("========================================");
      
      Journal(StringFormat("DAILY_PROFIT_PROTECTOR: Peak=%.2f Equity=%.2f Giveback=%.0f%%",
                           g_PeakDailyEquity, currentEquity, InpDailyGivebackFrac*100.0));
      
      CloseAllPositions();
      CancelAllPendingOrders();
      g_DailyLossLimitHit = true; // Bloquear más operaciones hoy
      DS.hardStopped = true;
      return false;
   }
   
   return true;
}

// ==========================================================================
// [VALIDACIÓN ANTES DE ABRIR OPERACIÓN]
// ==========================================================================
bool CanOpenNewTrade(double stopLossPoints)
{
   if(!InpUsePropFirmMode) return true;
   
   if(!CheckDailyLoss()) return false;
   if(!CheckMaxDrawdown()) return false;
   if(IsInLossCooldown()) return false;
   
   // Riesgo de la nueva operación con TAPERING (no fijo)
   double effectiveRiskPct = GetEffectiveRiskPercent();
   if(effectiveRiskPct <= 0) return false;
   
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double newTradeRisk = balance * (effectiveRiskPct / 100.0);
   
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   double currentDailyLoss = g_DailyStartBalance - currentEquity;
   double maxDailyLoss = g_DailyStartBalance * (InpDailyBreakerPct / 100.0); // 3%
   
   if(currentDailyLoss + newTradeRisk > maxDailyLoss) {
      if(InpDebugMode) {
         PrintFormat("[RISK] Trade blocked: CurrentLoss=%.2f + NewRisk=%.2f > MaxDaily=%.2f",
                     currentDailyLoss, newTradeRisk, maxDailyLoss);
      }
      return false;
   }
   
   return true;
}

//======================== GUARDAS RIESGO ===========================
bool RiskGuardOK(){
  if(DS.hardStopped) return false;
  
  if(InpUsePropFirmMode) {
     if(!CheckDailyLoss()) return false;
     if(!CheckMaxDrawdown()) return false;
     if(IsInLossCooldown()) return false; // Revenge trading filter
  }

  if(!PeakDDGuardOK()) return false;

  if(!InpUsePropFirmMode) {
     double eq = AccountInfoDouble(ACCOUNT_EQUITY);
     double maxLossPct = InpMaxDailyLossPct/100.0 * eq;
     double maxLossAbs = (InpMaxDailyLossMoney>0? InpMaxDailyLossMoney:DBL_MAX);
     double cap = MathMin(maxLossPct, maxLossAbs);

     if(DS.todayPnL <= -cap){
       if(InpHardStopDaily){ DS.hardStopped=true; Journal("HARD STOP diario activado"); }
       return false;
     }
  }

  if(DS.consecLosses >= InpMaxConsecLosses){
    int cooldownSec = InpUsePropFirmMode ? (InpLossCooldownMinutes * 60) : InpLossCooldownSeconds;
    if(TimeCurrent() - DS.lastLossTime < cooldownSec) return false;
  }
  return true;
}

// [SOLUCIÓN 2: MARKET STATE WINDOW]
bool MarketStateConfirmed() {
    // No operar los primeros minutos "ciegos" donde el spread es alto y la dirección errática
    if(TimeCurrent() < DS.sessionStartDT + InpMarketStateMinutes * 60) return false;
    return true;
}

// [SOLUCIÓN 6: DAILY RANGE EXHAUSTION]
bool DailyRangeExhausted() {
    double atrD1 = 0;
    int h = iATR(_Symbol, PERIOD_D1, 20);
    double buf[1];
    if(CopyBuffer(h, 0, 0, 1, buf) > 0) atrD1 = buf[0];
    IndicatorRelease(h);
    
    if(atrD1 <= 0) return false;

    double highToday = iHigh(_Symbol, PERIOD_D1, 0);
    double lowToday  = iLow(_Symbol, PERIOD_D1, 0);
    double currentRange = highToday - lowToday;

    // Si ya hemos recorrido el 90% del ATR promedio, la probabilidad de continuación baja drásticamente
    if(currentRange > atrD1 * InpRangeExhaustionPct) return true;
    
    return false;
}

void UpdateDailyResetIfNeeded()
{
  datetime today = DayStart(TimeCurrent());
  if (today > DS.dayDate)
  {
    // Reset de día (tus reseteos existentes)
    SetupSessionTimes();
    
    // === AGREGA ESTAS LÍNEAS DE REINICIO AQUÍ ===
      DS.tradesToday = 0;
      DS.hardStopped = false; // <--- VITAL: Quita el freno del día anterior
      DS.triedBreakLong = false; 
      DS.triedBreakShort = false;
      DS.reentryLocked = false;
      // NUEVO: Resetear presupuesto de riesgo de la sesión
        g_SessionRiskUsed = 0.0;
        
      // PROP FIRM: Reset del balance diario (se actualiza automáticamente en CheckDailyLoss)
      if(InpUsePropFirmMode) {
         UpdateDailyStartBalance(); // Esto actualiza g_DailyStartBalance y resetea g_DailyLossLimitHit
      }

    // Recalcular VPW y VPM una vez por día
    VPW_ok = CalculateWeeklyProfile(InpWeeklyLookbackWeeks, VPW);
    VPM_ok = CalculateMonthlyProfile(InpMonthlyLookbackMonths, VPM);

    // --- Reset de pico de equity (opcional) ---
    if (InpUsePeakDDGuard && InpPeakDD_ResetDaily)
    {
      g_peak_eq   = AccountInfoDouble(ACCOUNT_EQUITY);
      g_peak_lock = false;
      g_peak_ts   = TimeCurrent();
      Journal("PeakDD reset diario: nuevo pico=" + DoubleToString(g_peak_eq, 2));
    }

    // Actualiza el marcador de "día actual" del estado
    DS.dayDate = today;
  }
}

//======================== JOURNAL =================================
void Journal(string msg){
  int h=FileOpen(InpJournalFile, FILE_WRITE|FILE_READ|FILE_CSV|FILE_SHARE_WRITE|FILE_SHARE_READ, ';');
  if(h==INVALID_HANDLE){
    h=FileOpen(InpJournalFile, FILE_WRITE|FILE_CSV, ';');
    if(h==INVALID_HANDLE) return;
    FileWrite(h, "time","symbol","magic","msg");
  }
  FileSeek(h,0,SEEK_END);
  FileWrite(h, TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS), _Symbol, (int)InpMagic, msg);
  FileClose(h);
}

//======================== STOPS HELPERS ============================
double TickStep(){ double s = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE); return (s>0 ? s : _Point); }
double StepNormalize(double p){ double s = TickStep(); if(s<=0) return NormalizeDouble(p, _Digits); return MathRound(p/s)*s; }
int StopsLevelPts(){ return (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL); }
bool PreparePendingParams(bool isLong, double &orderPrice, double &sl, double &tp, string &why){
  why="";
  MqlTick tk; if(!SymbolInfoTick(_Symbol, tk)) { why="no tick"; return false; }
  const double step  = TickStep();
  const int    minSL = StopsLevelPts();
  const double dmin  = (minSL>0? minSL*_Point : step);

  orderPrice = StepNormalize(orderPrice);
  if(isLong){ if(orderPrice <= tk.ask) orderPrice = StepNormalize(tk.ask + dmin); }
  else      { if(orderPrice >= tk.bid) orderPrice = StepNormalize(tk.bid - dmin); }

  if(isLong){
    if(!(sl < orderPrice)) sl = StepNormalize(orderPrice - dmin);
    if(!(tp > orderPrice)) tp = StepNormalize(orderPrice + dmin);
    if(orderPrice - sl < dmin) sl = StepNormalize(orderPrice - dmin);
    if(tp - orderPrice < dmin) tp = StepNormalize(orderPrice + dmin);
  }else{
    if(!(sl > orderPrice)) sl = StepNormalize(orderPrice + dmin);
    if(!(tp < orderPrice)) tp = StepNormalize(orderPrice - dmin);
    if(sl - orderPrice < dmin) sl = StepNormalize(orderPrice + dmin);
    if(orderPrice - tp < dmin) tp = StepNormalize(orderPrice - dmin);
  }
  return true;
}

//======================== ÓRDENES AUX ==============================
bool HavePendingNear(bool isLong,double level,double tolPts){
  int total=OrdersTotal();
  for(int i=0;i<total;i++){
    ulong ticket = OrderGetTicket(i);
    if(ticket==0) continue;
    if(!OrderSelect(ticket)) continue;
    if((string)OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
    if((long)OrderGetInteger(ORDER_MAGIC)!=(long)InpMagic) continue;

    ENUM_ORDER_TYPE typ=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
    if(isLong  && typ!=ORDER_TYPE_BUY_STOP)   continue;
    if(!isLong && typ!=ORDER_TYPE_SELL_STOP)  continue;

    double pr = OrderGetDouble(ORDER_PRICE_OPEN);
    if(MathAbs(pr - level) <= tolPts*_Point) return true;
  }
  return false;
}
void CancelStalePendings(){
  int total=OrdersTotal();
  for(int i=total-1;i>=0;i--){
    ulong ticket = OrderGetTicket(i);
    if(ticket==0) continue;
    if(!OrderSelect(ticket)) continue;
    if((string)OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
    if((long)OrderGetInteger(ORDER_MAGIC)!=(long)InpMagic) continue;

    ENUM_ORDER_TYPE typ=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
    if(typ!=ORDER_TYPE_BUY_STOP && typ!=ORDER_TYPE_SELL_STOP) continue;

    datetime tsetup=(datetime)OrderGetInteger(ORDER_TIME_SETUP);
    bool too_old = (InpPendingCancelMinutes>0 && (TimeCurrent()-tsetup) > InpPendingCancelMinutes*60);
    bool near_close = (TimeCurrent() > DS.sessionEndDT - InpLastEntryCutoffMin*60);
    if(too_old || near_close){
      trade.OrderDelete(ticket);
    }
  }
}
void ForceFlatIfSessionEnded(){
  if(!InpForceFlatAtSessionEnd) return;
  if(TimeCurrent() >= DS.sessionEndDT - 1){
    if(PositionSelect(_Symbol)){
      trade.PositionClose(_Symbol);
    }
    int total=OrdersTotal();
    for(int i=total-1;i>=0;i--){
      ulong ticket = OrderGetTicket(i);
      if(ticket==0) continue;
      if(!OrderSelect(ticket)) continue;
      if((string)OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      if((long)OrderGetInteger(ORDER_MAGIC)!=(long)InpMagic) continue;

      ENUM_ORDER_TYPE typ=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(typ==ORDER_TYPE_BUY_STOP || typ==ORDER_TYPE_SELL_STOP){
        trade.OrderDelete(ticket);
      }
    }
  }
}

//======================== APERTURA ================================
bool CanOpen()
{
   // --- 1. PREPARACIÓN DE DATOS TEMPORALES ---
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt); // <--- CORRECCIÓN: Primero llenamos la estructura

   // --- 2. FILTROS ESTADÍSTICOS ---

   // A. Filtro de Viernes
   // (Ahora 'dt' ya tiene los datos cargados correctamente)
   if(InpStat_SkipFridays && dt.day_of_week == 5) {
      if(InpDebugMode) Print("[Gate] Bloqueado: Es Viernes (Filtro Estadístico)"); 
      return false;
   }

   // B. Filtro Zona de Muerte (16:00 - 18:00)
   if(InpStat_AvoidDeathZone) {
      if(dt.hour >= InpDeathZoneStartH && dt.hour < InpDeathZoneEndH) {
         if(InpDebugMode) Print("[Gate] Bloqueado: Zona de Muerte (16h-18h)");
         return false;
      }
   }

   // --- 3. FILTROS INSTITUCIONALES ---

   // C. Ventana de Confirmación (Market State)
   if(!MarketStateConfirmed()) {
       if(InpDebugMode) Print("[Gate] Bloqueado: Market State Confirmation Window");
       return false;
   }

   // D. Agotamiento de Rango (Range Exhaustion)
   if(DailyRangeExhausted()) {
       if(InpDebugMode) Print("[Gate] Bloqueado: Daily Range Exhausted (>90% ATR)");
       return false;
   }

   // E. Presupuesto de Riesgo (Risk Budget)
   if(g_SessionRiskUsed >= InpSessionRiskBudget) {
       if(InpDebugMode) Print("[Gate] Bloqueado: Session Risk Budget Exceeded");
       return false;
   }

   // --- 4. FILTROS CLÁSICOS (Legacy) ---
   
   if(!RiskGuardOK()){ if(InpDebugMode) Print("[Gate] RiskGuard"); return false; }
   if(NewsWindowActive()){ if(InpDebugMode) Print("[Gate] News window active"); return false; }
   if(DS.tradesToday >= InpMaxTradesPerDay){ if(InpDebugMode) Print("[Gate] MaxTradesPerDay"); return false; }
   if(!InpAllowHedge && PositionSelect(_Symbol)){ if(InpDebugMode) Print("[Gate] Hedge blocked"); return false; }
   if(!InpReenterAfterTP && DS.reentryLocked){ if(InpDebugMode) Print("[Gate] Reentry locked"); return false; }
   
   // Hora límite de entrada (safety cutoff)
   if(TimeCurrent() > DS.sessionEndDT - InpLastEntryCutoffMin*60){ 
       if(InpDebugMode) Print("[Gate] LastEntryCutoff"); 
       return false; 
   }
   
   // Cooldown tras pérdida — MODULE 6: Escalating cooldown
   if(DS.lastLossTime > 0) {
       // Base cooldown
       int baseCooldown = InpUsePropFirmMode ? (InpLossCooldownMinutes * 60) : InpExitCooldownSeconds;
       // Escalate: 2+ consec losses = double cooldown (120 min), 3+ = triple
       int escalationMult = MathMax(1, DS.consecLosses);
       int effectiveCooldown = baseCooldown * escalationMult;
       // Cap at 3 hours maximum
       effectiveCooldown = MathMin(effectiveCooldown, 10800);

       if((TimeCurrent() - DS.lastLossTime) < effectiveCooldown) {
           if(InpDebugMode) PrintFormat("[Gate] EscalatedCooldown: %d sec (consec=%d)", effectiveCooldown, DS.consecLosses);
           return false;
       }
   }

   // Cooldown tras entrada
   if(DS.lastOpenTime > 0 && (TimeCurrent() - DS.lastOpenTime) < InpCooldownAfterEntrySec){
       if(InpDebugMode) Print("[Gate] CooldownAfterEntry");
       return false;
   }

   // MODULE 6: Block same-direction re-entry within 30 min after a loss in that direction
   if(g_lastTradeWasLoss && g_lastTradeCloseTime > 0) {
       int sameDirectionBlock = 1800;  // 30 minutes
       if((TimeCurrent() - g_lastTradeCloseTime) < sameDirectionBlock) {
           // This will be checked per-signal in ScanForSignals_Complete
           // Here we just log that the clustering guard is active
           if(InpDebugMode) Print("[Gate] Same-direction clustering guard active");
       }
   }

   // Spread
   if(!SpreadOK()){ if(InpDebugMode) Print("[Gate] Spread"); return false; }
   
   return true;
}

bool OpenMarket(bool isLong, double slPrice, double tpPrice, const string tag, double &lotsOut, double riskFactor=1.0) {
   if(!SymbolInfoTick(_Symbol, g_tick)) return false;
   if(!SpreadOK()) return false;

   double entry = isLong ? g_tick.ask : g_tick.bid;
   double stopPts = MathAbs(entry - slPrice) / _Point;

   // CALCULO DE RIESGO PARA EL BUDGET
   double riskPctForThisTrade = InpUsePropFirmMode ? GetEffectiveRiskPercent() : InpRiskPerTrade;
   riskPctForThisTrade *= riskFactor;

   // 1. CHEQUEO DE PRESUPUESTO DE RIESGO
   if(g_SessionRiskUsed + riskPctForThisTrade > InpSessionRiskBudget) {
       string msg = StringFormat("SKIPPING TRADE [%s]: Session Risk Budget Full (Used: %.2f%% + New: %.2f%% > Budget: %.2f%%)", 
                                 tag, g_SessionRiskUsed, riskPctForThisTrade, InpSessionRiskBudget);
       if(InpDebugMode) Print(msg);
       Journal(msg);
       return false;
   }

   // MODULE 6: Hard enforcement of max trades at execution level (not just in CanOpen)
   if(DS.tradesToday >= InpMaxTradesPerDay) {
      if(InpDebugMode) PrintFormat("[EXEC GATE] MaxTradesPerDay reached (%d/%d)", DS.tradesToday, InpMaxTradesPerDay);
      return false;
   }

   // 2. VALIDACIÓN PREVIA DE RIESGO (PROP FIRM)
   if(InpUsePropFirmMode && !CanOpenNewTrade(stopPts)) return false;

   // 3. CÁLCULO DE LOTES
   double lots = ComputeLots(stopPts, riskFactor);
   
   // 4. BLOQUEO DE SEGURIDAD (Lote Mínimo)
   if(lots <= 0.0) {
      string msg = StringFormat("SKIPPING TRADE [%s]: Account too small for safe risk. (StopPts=%.0f)", tag, stopPts);
      if(InpDebugMode) Print(msg);
      Journal(msg);
      return false;
   }
   
   // Filtros adicionales...
   if(InpAvoidPOC_RadiusPoints>0 && NearPOC(entry)) return false;
   DS.peakProfPts=0.0;
   
   if(InpGentleForcedEntries && !DS.IB_ready){
      if(DS.tradesToday >= InpGentleMaxPerDay) return false;
      if(stopPts > InpGentleMaxSLPoints) return false;
      if(NearPOC(entry)) return false;
   }

   // Ejecución
   trade.SetExpertMagicNumber(InpMagic); 
   trade.SetDeviationInPoints(InpSlippage);
   
   bool ok = isLong ? trade.Buy(lots, _Symbol, 0.0, slPrice, tpPrice, tag)
                    : trade.Sell(lots, _Symbol, 0.0, slPrice, tpPrice, tag);
                    
   if(ok){
      DS.tradesToday++; 
      DS.havePos=true; 
      DS.isLong=isLong; 
      DS.posEntry=entry; 
      DS.posSL=slPrice; 
      DS.posTP=tpPrice;
      DS.posRiskPts=MathAbs(entry-slPrice)/_Point; 
      DS.posEntryTime=TimeCurrent(); 
      DS.breakEvenSet=false; 
      DS.scaled1=false; 
      DS.posVolume=lots;
      DS.lastSetup=g_curSetup; 
      DS.lastOpenTime=TimeCurrent();
      
      // --- CORRECCIÓN: ACTUALIZAR EL RIESGO USADO ---
      g_SessionRiskUsed += riskPctForThisTrade;
      // ----------------------------------------------
      
      Journal(StringFormat("OPEN %s lots=%.2f (RiskFactor=%.2f) UsedSessionRisk=%.2f%%", 
               isLong?"BUY":"SELL", lots, riskFactor, g_SessionRiskUsed));
      
      lotsOut=lots;
      TelemetryEntry("OPEN", SetupName(g_curSetup), isLong, entry, slPrice, tpPrice, lots);
   }
   return ok;
}

bool PlaceStopOrder(bool isLong, double level, double slPrice, double tpPrice, const string tag, double &lotsOut, double riskFactor=1.0) {
   if(!SymbolInfoTick(_Symbol, g_tick)) return false;
   if(!SpreadOK()) return false;
   if(slPrice==0.0 || tpPrice==0.0) return false;
   if(InpAvoidPOC_RadiusPoints>0 && NearPOC(level)) return false;

   // evita duplicados cerca
   if(HavePendingNear(isLong, level, InpMinDistanceBetweenPendingsPts)) return false;

   double orderPrice = level + (isLong ? +InpStopBufferPoints*_Point : -InpStopBufferPoints*_Point);
   string why; 
   if(!PreparePendingParams(isLong, orderPrice, slPrice, tpPrice, why)){ 
      if(InpDebugMode) Print("PreparePendingParams fail: ", why); 
      return false; 
   }

   double stopPts = MathAbs(orderPrice - slPrice) / _Point;
   
   // PROP FIRM: Validar antes de colocar orden pendiente
   if(InpUsePropFirmMode && !CanOpenNewTrade(stopPts)) {
      if(InpDebugMode) Print("[RISK] Pending order blocked: Would exceed daily loss limit");
      return false;
   }

   // --- Cálculo de lote con validación ESTRICTA ---
   double effectiveRiskPct = InpUsePropFirmMode ? (GetEffectiveRiskPercent() * riskFactor) : (InpRiskPerTrade * riskFactor);
   double minLotBroker = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double lots = ComputeLots(stopPts, riskFactor);
   double theoreticalLot = GetTheoreticalLot(stopPts, effectiveRiskPct);
   
   double eqNow = AccountInfoDouble(ACCOUNT_EQUITY);
   double ddDailyPct = (g_DailyStartBalance > 0) ? ((g_DailyStartBalance - eqNow) / g_DailyStartBalance) * 100.0 : 0.0;
   PrintFormat("[RISK PENDING] Balance Inicial Día: %.2f | Equity Actual: %.2f | Drawdown Diario: %.2f%%",
               g_DailyStartBalance, eqNow, ddDailyPct);
   PrintFormat("[RISK PENDING] Riesgo Calculado: %.2f%% | Lote Teórico: %.5f | Lote Mínimo Broker: %.5f | Lote Final: %.5f",
               effectiveRiskPct, theoreticalLot, minLotBroker, lots);
   
   if(lots <= 0.0) {
      Print("RIESGO CRÍTICO: El capital actual no permite colocar orden pendiente (lote bajo mínimo). Operación cancelada.");
      Journal("PENDING_BLOCKED: Lot below broker minimum - not placing order");
      return false;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippage);

   datetime exp = DS.sessionEndDT - 5;
   if(InpPendingCancelMinutes > 0){
      datetime cand = TimeCurrent() + InpPendingCancelMinutes*60;
      if(cand < exp) exp = cand;
   }

   bool ok = (isLong ? trade.BuyStop(lots, orderPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_SPECIFIED, exp, tag)
                     : trade.SellStop(lots, orderPrice, _Symbol, slPrice, tpPrice, ORDER_TIME_SPECIFIED, exp, tag));
                     
   if(ok){
      DS.lastSetup=g_curSetup;
      Journal(StringFormat("PENDING %sSTOP lots=%.2f (RF=%.2f) @%.5f SL=%.5f TP=%.5f EXP=%s [%s]",
                           isLong?"BUY":"SELL", lots, riskFactor, orderPrice, slPrice, tpPrice,
                           TimeToString(exp, TIME_MINUTES), tag));
   }
   lotsOut=lots;
   TelemetryEntry("PENDING", SetupName(g_curSetup), isLong, orderPrice, slPrice, tpPrice, lots);
   return ok;
}

//======================== TRAILING / GESTIÓN =======================
void UpdateIntradayVP(){
  if(TimeCurrent()<DS.sessionStartDT || TimeCurrent()>DS.sessionEndDT) return;
  double pMin,pMax,tick,POCp,minPrice; long totalVol,POCv; int pocIdx,binsOut; double avgBin,maxVol;
  BuildVolumeProfile(DS.sessionStartDT, TimeCurrent(), pMin,pMax,tick,totalVol,POCp,POCv,pocIdx,avgBin,maxVol,minPrice,binsOut);
}
void TrailByHVNLVN(){
  if(!DS.havePos) return;
  if(InpTrailOnlyAfterBE && !DS.breakEvenSet) return;
  double px = DS.isLong? SymbolInfoDouble(_Symbol,SYMBOL_BID) : SymbolInfoDouble(_Symbol,SYMBOL_ASK);
  double profPts = (DS.isLong ? (px - DS.posEntry) : (DS.posEntry - px)) / _Point;
  if(DS.posRiskPts<=0 || profPts < 1.5*DS.posRiskPts) return;

  if(vpBins<=0) return;
  if(!PositionSelect(_Symbol)) return;

  double slNow=PositionGetDouble(POSITION_SL), tpNow=PositionGetDouble(POSITION_TP);
  double sum=0; int cnt=0; for(int i=0;i<vpBins;i++){ if(volBins[i]>0){ sum+=volBins[i]; cnt++; } }
  double avg=(cnt>0)? sum/(double)cnt : 0.0; if(avg<=0) return;
  int idxCur=(int)MathFloor((px - vpMin)/VP_BinPointsPts); if(idxCur<0) idxCur=0; if(idxCur>=vpBins) idxCur=vpBins-1;

  double buffer=InpTrailBufferPoints*_Point; double trail=0.0;
  if(DS.isLong){
    for(int i=idxCur;i>=0;i--){
      if(volBins[i]>0 && volBins[i] <= avg*InpLVN_ThresholdMult){
        double lvl=vpMin + (i+0.5)*VP_BinPointsPts;
        double minSL = DS.breakEvenSet? (DS.posEntry + InpBE_BufferPoints*_Point) : -DBL_MAX;
        double newSL = lvl - buffer;
        if(newSL>slNow && newSL>=minSL){ trail=newSL; break; }
      }
    }
  } else {
    for(int i=idxCur;i<vpBins;i++){
      if(volBins[i] >= avg*InpHVN_ThresholdMult){
        double lvl=vpMin + (i+0.5)*VP_BinPointsPts;
        double maxSL = DS.breakEvenSet? (DS.posEntry - InpBE_BufferPoints*_Point) : DBL_MAX;
        double newSL = lvl + buffer;
        if( (slNow==0.0 || newSL<slNow) && newSL<=maxSL){ trail=newSL; break; }
      }
    }
  }

  if(trail>0.0){
     double newSL = NormalizeDouble(trail,_Digits);
     SafePositionModifySymbol(_Symbol, newSL, tpNow);
     if(InpDebugMode) Print("Trailing HVN/LVN -> ", newSL);
  }
}

void TrailByATR(){
  if(!DS.havePos || !InpUseATRtrailing) return;
  if(!PositionSelect(_Symbol)) return;
  double px = DS.isLong? SymbolInfoDouble(_Symbol,SYMBOL_BID) : SymbolInfoDouble(_Symbol,SYMBOL_ASK);
  double profPts = (DS.isLong ? (px - DS.posEntry) : (DS.posEntry - px)) / _Point;
  if(DS.posRiskPts<=0 || profPts < 1.5*DS.posRiskPts) return;

  double slNow=PositionGetDouble(POSITION_SL), tpNow=PositionGetDouble(POSITION_TP);
  hATR=iATR(_Symbol, PERIOD_CURRENT, InpATRperiodTrail);
  if(hATR==INVALID_HANDLE) return;
  double b[]; ArraySetAsSeries(b,true);
  if(CopyBuffer(hATR,0,0,1,b)<=0){ IndicatorRelease(hATR); return; }
  double atr=b[0]*InpTrail_ATR_Mult; IndicatorRelease(hATR);
  double newSL=slNow;
  if(DS.isLong){ double cand=px-atr; if(cand>slNow) newSL=cand; }
  else{ double cand=px+atr; if(slNow==0.0 || cand<slNow) newSL=cand; }
  if(newSL!=slNow){
   double slNew = NormalizeDouble(newSL,_Digits);
   if(SafePositionModifySymbol(_Symbol, slNew, tpNow)){
      if(InpDebugMode) Print("Trailing ATR -> ", slNew);
   }
}}

bool AllowedAttempt(SETUP_TYPE st,bool isLong){
  if(st==ST_BREAK)   return (isLong ? !DS.triedBreakLong   : !DS.triedBreakShort);
  if(st==ST_RETEST)  return (isLong ? !DS.triedRetestLong  : !DS.triedRetestShort);
  if(st==ST_OII)     return true;   // OII nunca bloquea intentos
  // El resto de setups tampoco consumen intentos diarios:
  if(st==ST_GAP_FADE || st==ST_GAP_CONT || st==ST_IB_DIRECT_BREAK) return true;
  return true;
}

void ManagePosition(){
  if(!DS.havePos) return;
  if(!PositionSelect(_Symbol)) return;

  double px = DS.isLong? SymbolInfoDouble(_Symbol,SYMBOL_BID) : SymbolInfoDouble(_Symbol,SYMBOL_ASK);
  double slNow = PositionGetDouble(POSITION_SL);
  double tpNow = PositionGetDouble(POSITION_TP);
  double vol   = PositionGetDouble(POSITION_VOLUME);

  double profPts = (DS.isLong ? (px - DS.posEntry) : (DS.posEntry - px)) / _Point;

if(profPts>DS.peakProfPts) DS.peakProfPts=profPts;

if(InpUseNoGiveback && DS.posRiskPts>0 && DS.peakProfPts >= 1.0*DS.posRiskPts){
  if(!PositionSelect(_Symbol)) return;
  double slNow=PositionGetDouble(POSITION_SL);
  double tpNow=PositionGetDouble(POSITION_TP);
  double lockPts = DS.peakProfPts*(1.0-InpGivebackFrac);
  double minLock = MathMax(lockPts, InpBE_BufferPoints);
  double newSL = DS.posEntry + (DS.isLong? +minLock*_Point : -minLock*_Point);
   bool better = (DS.isLong ? newSL>slNow : (slNow==0.0 || newSL<slNow));
  if(better){
     double slNew = NormalizeDouble(newSL,_Digits);
     SafePositionModifySymbol(_Symbol, slNew, tpNow);
  }
}
// al inicio, después de calcular profPts:
double R = DS.posRiskPts; // ya en puntos
// Time-stop GAP_FADE si no avanza 0.5R en 30-45 minutos
if( (DS.lastSetup==ST_GAP_FADE || DS.lastSetup==ST_GAP_CONT) ){
   int held = (int)(TimeCurrent()-DS.posEntryTime);
   if(held >= 40*60){ // 40 min (hazlo input si quieres)
      if(profPts < 0.5*R){ // no progresa
         trade.PositionClose(_Symbol);
         DS.havePos=false;
         Journal("TIME-STOP GAP exit");
         return;
      }
   }
}

  // Time-stop
  if(InpMaxMinutesInTrade>0 && (TimeCurrent()-DS.posEntryTime) >= InpMaxMinutesInTrade*60){
    trade.PositionClose(_Symbol);
    DS.havePos=false;
    Journal("TIME-STOP exit");
    return;
  }

  // Break-even
  if(InpUseBEat1R && !DS.breakEvenSet && DS.posRiskPts > 0){
    if(TimeCurrent() - DS.posEntryTime >= InpBE_MinHoldSeconds &&
       profPts >= InpBE_RMultiple * DS.posRiskPts)
    {
      double newSL = DS.posEntry + (DS.isLong? +InpBE_BufferPoints*_Point : -InpBE_BufferPoints*_Point);
      if( (DS.isLong && (slNow==0.0 || newSL>slNow)) || (!DS.isLong && (slNow==0.0 || newSL<slNow)) )
      {
                double slNew = NormalizeDouble(newSL,_Digits);
        if(SafePositionModifySymbol(_Symbol, slNew, tpNow)){
           DS.breakEvenSet = true;
        }
      }
    }
  }

  // Scale-out en R1
  if(InpUseScaleOut && !DS.scaled1 && DS.posRiskPts > 0){
    double targetPts = InpScale1_R * DS.posRiskPts;
    double minLot    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    bool   allowScale = (vol >= minLot * 2.0);
    if(allowScale && profPts >= targetPts){
double part = MathMax(minLot, NormalizeDouble(vol / InpScale1_Frac, 2));
      if(trade.PositionClosePartial(_Symbol, part, (ulong)InpSlippage)){
  DS.scaled1 = true;
  if(InpBEatScale1){
    double tpN = PositionGetDouble(POSITION_TP);
    double newSL = DS.posEntry + (DS.isLong ? +InpBE_BufferPoints*_Point : -InpBE_BufferPoints*_Point);
    double slNew = NormalizeDouble(newSL,_Digits);
    if(SafePositionModifySymbol(_Symbol, slNew, tpN)){
       DS.breakEvenSet = true;
    }
  }
        Journal(StringFormat("SCALE1 close %.2f lots @R=%.2f", part, InpScale1_R));
      }
    }
  }

  if(InpUseHVNLVNtrail) TrailByHVNLVN();
  if(InpUseATRtrailing)  TrailByATR();
}

//======================== INIT/DEINIT/TICK/TRANS ===================
int OnInit(){
  g_digits=(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS); g_point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
  trade.SetExpertMagicNumber(InpMagic);

  // ========================================================================
  // PROP FIRM RISK MANAGEMENT: INICIALIZACIÓN
  // ========================================================================
  if(InpUsePropFirmMode) {
     g_InitialBalance = AccountInfoDouble(ACCOUNT_BALANCE);
     if(g_InitialBalance <= 0) {
        Print("ERROR: Invalid initial balance: ", g_InitialBalance);
        return INIT_FAILED;
     }
     
     // Inicializar balance del día
     MqlDateTime dt;
     TimeToStruct(TimeCurrent(), dt);
     g_CurrentDayOfYear = dt.day_of_year;
     g_DailyStartBalance = g_InitialBalance;
     g_PeakDailyEquity = g_InitialBalance;
     g_DailyProfitProtectorActive = false;
     g_DailyLossLimitHit = false;
     g_TotalDrawdownLimitHit = false;
     
     Print("========================================");
     Print("PROP FIRM RISK MANAGEMENT (Defensa en Profundidad)");
     PrintFormat("Initial Balance: %.2f", g_InitialBalance);
     PrintFormat("Daily Breaker: %.2f%% | Max Total DD: %.2f%%", InpDailyBreakerPct, InpMaxTotalDrawdownPct);
     PrintFormat("Risk Tapering Buffer: %.2f%% | Min Risk: %.2f%%", InpRiskTaperingBufferPct, InpMinRiskPct);
     PrintFormat("Loss Cooldown: %d min | Profit Protector: +%.2f%% trigger, %.0f%% giveback", 
                 InpLossCooldownMinutes, InpDailyProfitTriggerPct, InpDailyGivebackFrac*100.0);
     Print("========================================");
     
     Journal(StringFormat("PROP_FIRM_INIT: Balance=%.2f DailyLimit=%.2f%% TotalDD=%.2f%% RiskPerTrade=%.2f%%",
                          g_InitialBalance, InpMaxDailyLossPct, InpMaxTotalDrawdownPct, InpRiskPerTrade));
  }

  if(InpFuturesOnly && !IsIndexSymbol()){
    Print("FuturesOnly=ON: símbolo no permitido: ", _Symbol, ". Whitelist=", InpIndexWhitelist);
    return INIT_FAILED;
  }

  VAcount=0; for(int k=0;k<MAX_VA_STORE;k++){ VAStore[k].POC=0; VAStore[k].VAH=0; VAStore[k].VAL=0; VAStore[k].HVN=0; VAStore[k].LVN=0; VAStore[k].day=0; VAStore[k].valid=false; }
  if(!SetupSessionTimes()){ Print("Error horarios HH:MM"); return INIT_PARAMETERS_INCORRECT; }
  hATR_D1=iATR(_Symbol,PERIOD_D1,14); if(hATR_D1==INVALID_HANDLE){ Print("Error creando ATR D1: ",GetLastError()); return INIT_FAILED; }

  // EMA M15
  hEMA_Fast_M15 = iMA(_Symbol, PERIOD_M15, InpEMAFastPeriod, 0, MODE_EMA, PRICE_CLOSE);
  if(InpUseSlowEMA) hEMA_Slow_M15 = iMA(_Symbol, PERIOD_M15, InpEMASlowPeriod, 0, MODE_EMA, PRICE_CLOSE);

FillBase(gExitProfile);
// Si quieres fijar un override por defecto, descomenta uno:
// if(InpUseExitOverride_BO_RET)   ApplyBORet(gExitProfile);
// if(InpUseExitOverride_FADE)     ApplyFade(gExitProfile);

  DS.prevVAok=GetLatestPrevVA(DS.prevVA);
  VPW_ok = CalculateWeeklyProfile(InpWeeklyLookbackWeeks, VPW);
VPM_ok = CalculateMonthlyProfile(InpMonthlyLookbackMonths, VPM);

// INICIALIZACIÓN INSTITUCIONAL
   if(InpUseInstitutionalEngine) {
      // 1. Indicador ATR para el Gobernador
      hATR = iATR(_Symbol, PERIOD_M5, 14);
      if(hATR == INVALID_HANDLE) { Print("Error init ATR"); return INIT_FAILED; }
      
      // 2. Market Depth (OFI)
      if(MarketBookAdd(_Symbol)) {
         g_OFI_Available = true;
         Print("MarketBook Agregado exitosamente.");
      } else {
         Print("AVISO: MarketBook no disponible. OFI desactivado.");
         g_OFI_Available = false;
      }
      
      // 3. Inicializar Perfil de Volumen Incremental
      ResetVolumeProfile();
   }
   
   // Reset de Equity Guard
   g_MaxEquityToday = AccountInfoDouble(ACCOUNT_EQUITY);
   
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason){
  if(hATR_D1!=INVALID_HANDLE) IndicatorRelease(hATR_D1);
  if(hEMA_Fast_M15!=INVALID_HANDLE) IndicatorRelease(hEMA_Fast_M15);
  if(hEMA_Slow_M15!=INVALID_HANDLE) IndicatorRelease(hEMA_Slow_M15);
  int total=ObjectsTotal(0,0); for(int i=total-1;i>=0;i--){ string nm=ObjectName(0,i); if(StringFind(nm,"VPHist_")==0) ObjectDelete(0,nm); }
if(InpUseOFI_Filter) MarketBookRelease(_Symbol);
   ArrayFree(g_VolMap);
   if(g_OFI_Available) MarketBookRelease(_Symbol);
   IndicatorRelease(hATR);
}

//+------------------------------------------------------------------+
//| OnTick() CORREGIDA                                               |
//+------------------------------------------------------------------+
void OnTick(){
   if(!SymbolInfoTick(_Symbol, g_tick)) return;

   // =======================================================================
   // PROP FIRM RISK: VERIFICACIÓN CONTINUA (PRIORIDAD MÁXIMA)
   // =======================================================================
   if(InpUsePropFirmMode) {
      if(!CheckMaxDrawdown()) return;
      if(!CheckDailyLoss()) return;
      // Protector de ganancias diarias: si día verde y devolvemos 50%, cerrar todo
      if(!CheckDailyProfitProtector()) return;
      
      // Actualizar pico de equidad del día (para el protector de ganancias)
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      if(eq > g_PeakDailyEquity) g_PeakDailyEquity = eq;
   }

   // =======================================================================
   //                      FASE 1: GESTIÓN DE POSICIONES (NUEVA)
   // =======================================================================
   if(PositionsTotal() > 0) {
      DS.havePos = true;
      
      // ELIMINADO: Ya no necesitamos identificar la estrategia (sId) 
      // ni construir perfiles (activeProfile).
      
      // EJECUCIÓN: Llamamos directamente a la nueva gestión cuantitativa
      ManagePosition_QuantLevels(); 
      
      return; // EXIT EARLY - No buscar nuevas señales mientras hay posición
   } else {
      DS.havePos = false;
   }

   // =======================================================================
   //                     FASE 2: HOUSEKEEPING EN NEW BAR M5
   // =======================================================================
   datetime curM5 = iTime(_Symbol, PERIOD_M5, 0);
   if(curM5 != g_LastM5Bar){
      g_LastM5Bar = curM5;
      
      UpdateDailyResetIfNeeded();        
      UpdateIBIfWindow();                
      EnsureIBFallback();                
      EnsurePrevVA();                    
      ComputeOvernightStats();
      
      if(InpUseInstitutionalEngine){
         UpdateMarketRegime();
         UpdateIncrementalVP(); 
      }
      
      CancelStalePendings();
   }
   
   // =======================================================================
   //                     FASE 3: EQUITY GUARD & FILTROS RÁPIDOS
   // =======================================================================
   CheckEquityGuard(); 
   if(DS.hardStopped) return; 

   // Filtros de sesión (fast fail)
   bool inGapWindow = (InpUseGapEngine && 
                       TimeCurrent() >= DS.sessionStartDT - 60 && 
                       TimeCurrent() <= DS.sessionStartDT + (InpGapWindowMinutes*60) + 120);
   
   if(TimeCurrent() < DS.sessionStartDT + InpRTHMarginMin*60 && !inGapWindow) return;
   if(TimeCurrent() > DS.sessionEndDT - InpRTHMarginMin*60) return;
   
   // Gap Metrics
   if(InpUseGapEngine && (!GS.ready || GS.measuredAt < DS.sessionStartDT) && inGapWindow){
      CalcGapMetricsUS500(GS);
   }
   
   ForceFlatIfSessionEnded();

   // =======================================================================
   //                     FASE 4: FILTROS PRE-SEÑAL
   // =======================================================================
   if(OrdersTotal() > 0) return; 
   if(!SpreadOK()) return;
   
   string blockReason = CanOpenReason();
   if(blockReason != "OK"){
      static datetime lastDump = 0;
      if(TimeCurrent() - lastDump >= 60){
         if(InpDebugMode) Print("[BLOCK] ", blockReason);
         DumpGateState(inGapWindow);
         lastDump = TimeCurrent();
      }
      return;
   }
   
   if(!InpAllowHedge && DS.havePos) return;
   if(TimeCurrent() - DS.lastOpenTime < InpCooldownAfterEntrySec) return;
   if(DS.tradesToday >= InpMaxTradesPerDay) return;

   // =======================================================================
   //                     FASE 5: SEÑALES SOLO EN NEW BAR M1
   // =======================================================================
   datetime curM1 = iTime(_Symbol, PERIOD_M1, 0);
   if(curM1 != g_LastM1Bar){
      g_LastM1Bar = curM1;
      UpdateIntradayVP();
      ScanForSignals_Complete();
   }
   // ... (código existente dentro de OnTick)

   // --- DEBUGGER DE SILENCIO (Pegar al final de OnTick) ---
   static datetime lastPrint = 0;
   if(InpDebugMode && TimeCurrent() - lastPrint > 60) { // Imprime cada 1 min si Debug=true
       string reason = CanOpenReason();
       string thesis = EnumToString(g_SessionThesis);
       bool isWaiting = (g_SessionThesis == THESIS_WAITING);
       
       PrintFormat("STATUS DIAGNOSTIC >> Thesis: %s | BlockReason: %s | VA_OK: %s | ON_Ready: %s | TradesToday: %d | RiskUsed: %.2f%%",
           thesis, reason, (string)DS.prevVAok, (string)DS.ON_ready, DS.tradesToday, g_SessionRiskUsed);
       
       lastPrint = TimeCurrent();
   }
} // <--- Fin de OnTick


// ==========================================================================
// [MODULE 5: SMART EXIT ENGINE — STRUCTURAL EXITS]
// - BE at 1.0R with ATR-based buffer (not fixed points)
// - Scale-out partial at nearest structural level
// - Trailing at 1.5R+ using best of ATR trail and HVN/LVN
// - Stagnation detector: tighten trail if flat for 60+ min in profit
// - Session end force-flat
// ==========================================================================
void ManagePosition_QuantLevels() {
   if(!PositionSelect(_Symbol)) return;

   bool isLong = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double curr = PositionGetDouble(POSITION_PRICE_CURRENT);
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl   = PositionGetDouble(POSITION_SL);
   double tp   = PositionGetDouble(POSITION_TP);
   double vol  = PositionGetDouble(POSITION_VOLUME);
   datetime tOpen = (datetime)PositionGetInteger(POSITION_TIME);

   double profitPts = (isLong ? (curr - open) : (open - curr)) / _Point;

   // ATR for dynamic buffer
   double atr = ATR_M5(14);
   if(atr <= 0) return;
   double atrPts = atr / _Point;

   // Risk in points
   double riskDist = (DS.posRiskPts > 0) ? DS.posRiskPts : atrPts * 2.0;

   // Track peak profit for no-giveback logic
   if(profitPts > DS.peakProfPts) DS.peakProfPts = profitPts;

   double newSL = 0.0;
   bool modify = false;

   // --- SESSION END FORCE-FLAT (10 min before close) ---
   if(TimeCurrent() >= DS.sessionEndDT - 600) {
       trade.PositionClose(_Symbol);
       DS.havePos = false;
       Journal("SESSION-END force flat");
       return;
   }

   // --- STAGNATION DETECTOR ---
   // If trade is in profit (>0.3R) but hasn't moved in 60+ min, tighten trail
   int holdSec = (int)(TimeCurrent() - tOpen);
   bool isStagnating = (holdSec >= 3600 && profitPts > 0.3 * riskDist && profitPts < 1.5 * riskDist);

   // --- NIVEL 1: BREAK-EVEN at 1.0R with ATR buffer ---
   double beBufPts = MathMax(InpBE_BufferPoints, atrPts * 0.3);  // ATR-based buffer, min from input
   if(!DS.breakEvenSet && profitPts >= (1.0 * riskDist)) {
      newSL = isLong ? (open + beBufPts * _Point) : (open - beBufPts * _Point);
      bool better = isLong ? (newSL > sl || sl == 0) : (sl == 0 || newSL < sl);
      if(better) {
         modify = true;
         DS.breakEvenSet = true;
      }
   }

   // --- NIVEL 1.5: STAGNATION TIGHTENING ---
   if(isStagnating && DS.breakEvenSet) {
      // Lock 50% of current profit
      double lockPts = profitPts * 0.5;
      double stagSL = isLong ? (open + lockPts * _Point) : (open - lockPts * _Point);
      bool better = isLong ? (stagSL > sl) : (sl == 0 || stagSL < sl);
      if(better) { newSL = stagSL; modify = true; }
   }

   // --- NIVEL 2: SCALE-OUT PARTIAL at 1.5R ---
   if(!DS.scaled1 && profitPts >= (1.5 * riskDist)) {
      double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      if(vol >= minLot * 2.0) {
         double part = MathMax(minLot, NormalizeDouble(vol / 3.0, 2));  // Close ~1/3
         if(trade.PositionClosePartial(_Symbol, part, (ulong)InpSlippage)) {
            DS.scaled1 = true;
            // Move SL to lock 0.75R after partial
            double lockSL = isLong ? (open + 0.75 * riskDist * _Point) : (open - 0.75 * riskDist * _Point);
            bool better = isLong ? (lockSL > sl) : (sl == 0 || lockSL < sl);
            if(better) { newSL = lockSL; modify = true; }
            Journal(StringFormat("SCALE1 close %.2f lots @%.1fR", part, profitPts/riskDist));
         }
      }
   }

   // --- NIVEL 3: TRAILING at 1.5R+ using ATR ---
   if(profitPts >= (1.5 * riskDist)) {
      double trailDist = atr * 1.5;  // 1.5 ATR trailing distance
      double proposedSL = isLong ? (curr - trailDist) : (curr + trailDist);

      bool better = isLong ? (proposedSL > sl) : (sl == 0 || proposedSL < sl);
      if(better) { newSL = proposedSL; modify = true; }
   }

   // --- NO-GIVEBACK TRAILING (works at any profit level after BE) ---
   if(DS.breakEvenSet && DS.peakProfPts >= 1.0 * riskDist) {
      double lockPts = DS.peakProfPts * (1.0 - InpGivebackFrac);
      double minLock = MathMax(lockPts, beBufPts);
      double ngSL = isLong ? (open + minLock * _Point) : (open - minLock * _Point);
      bool better = isLong ? (ngSL > sl) : (sl == 0 || ngSL < sl);
      if(better) { newSL = ngSL; modify = true; }
   }

   // --- EJECUTAR MODIFICACIÓN ---
   if(modify && newSL != 0) {
       newSL = NormalizeDouble(newSL, _Digits);
       double minDist = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
       if(MathAbs(curr - newSL) > minDist) {
           SafePositionModifySymbol(_Symbol, newSL, tp);
       }
   }
}

//+------------------------------------------------------------------+
//| CEREBRO HÍBRIDO: INSTITUCIONAL (Dalton) + LEGACY (Breakout/Gap)  |
//+------------------------------------------------------------------+
void ScanForSignals_Complete() {
    // 1. ACTUALIZAR TESIS
    UpdateSessionThesis();

    // 2. DECLARACIÓN DE VARIABLES (Aquí estaba el error, faltaban estas líneas)
    double riskFactor = 1.0;
    if (g_SessionThesis == THESIS_NEUTRAL_UNCERTAIN) riskFactor = 0.5;

    double rrTarget = InpRR_Balance; // Objetivo RR por defecto
    
    // Variables de control de flujo
    bool haveSig = false;   // <--- Esta faltaba y causaba 15 errores
    bool wantLong = false;
    
    g_isONtrade = false; 
    g_curSetup = ST_NONE;

    double entry = 0, sl = 0, tp = 0;

    // --- FILTRO LONG ONLY (Si está activado) ---
    if (InpStat_LongOnly) {
        g_Perms.allowShort = false;
        g_Perms.allowLong = true;
    }

    // --- MODULE 6: Same-direction clustering guard ---
    // Block re-entry in same direction within 30 min after a loss in that direction
    if(g_lastTradeWasLoss && g_lastTradeCloseTime > 0 && (TimeCurrent() - g_lastTradeCloseTime) < 1800) {
        if(g_lastTradeDirLong) g_Perms.allowLong = false;    // Lost on long → block longs 30 min
        else                   g_Perms.allowShort = false;   // Lost on short → block shorts 30 min
    }

    // =================================================================
    // PRIORIDAD 1: ESTRATEGIAS INSTITUCIONALES (DALTON / AMT)
    // Si estas dan señal, entramos y SALIMOS de la función (return).
    // =================================================================

    // A. REGLA DEL 80% (Alta Probabilidad)
    // MODULE 1 FIX: Route through OpenMarket() gateway, enforce StrategyAllowed(), no risk inflation
    if (!haveSig && StrategyAllowed(ST_FADE) && Strategy_80PercentRule(wantLong, entry, sl, tp)) {
        if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
            haveSig = true;
            g_curSetup = ST_FADE;
            double lots = 0;
            if (OpenMarket(wantLong, sl, tp, (wantLong ? "Dalton_80_L" : "Dalton_80_S"), lots, riskFactor)) {
                return;
            }
            haveSig = false;
        }
    }

    // B. FALLO DE SUBASTA (Failed Auction)
    // MODULE 1 FIX: Route through OpenMarket() gateway, enforce StrategyAllowed()
    if (!haveSig && StrategyAllowed(ST_RETEST) && Strategy_FailedAuction(wantLong, entry, sl)) {
        if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
            // TP al POC de ayer (Reversión a la media)
            tp = DS.prevVA.POC;
            haveSig = true;
            g_curSetup = ST_RETEST;
            double lots = 0;
            if (OpenMarket(wantLong, sl, tp, (wantLong ? "FailedAuc_L" : "FailedAuc_S"), lots, riskFactor)) {
                return;
            }
            haveSig = false;
        }
    }

    // =================================================================
    // PRIORIDAD 2: ESTRATEGIAS LEGACY (Breakout, Gap, OII)
    // Solo se ejecutan si las institucionales no dieron señal.
    // =================================================================

    // 1. OII (OVERNIGHT INVENTORY)
    if (!haveSig && StrategyAllowed(ST_OII)) {
        if (OvernightInventorySignal(wantLong)) {
            if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
                haveSig = true;
                g_curSetup = ST_OII;
                g_isONtrade = true;

                entry = (wantLong ? g_tick.ask : g_tick.bid);
                ComputeInitialSLTP(wantLong, entry, sl, tp, 2.0); // RR 2.0

                if (sl != 0 && tp != 0) {
                    double lots = 0;
                    if (OpenMarket(wantLong, sl, tp, (wantLong ? "OII_L" : "OII_S"), lots, 1.0)) {
                        return;
                    }
                }
                haveSig = false;
            }
        }
    }

    // 2. GAP ENGINE (FADE / CONT)
    if (!haveSig && InpUseGapEngine) {
        // Gap Continuation
        if (StrategyAllowed(ST_GAP_CONT) && GapContSignalUS500(wantLong)) {
            if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
                haveSig = true;
                g_curSetup = ST_GAP_CONT;
                double hi = iHigh(_Symbol, PERIOD_M1, 1);
                double lo = iLow(_Symbol, PERIOD_M1, 1);
                double trigger = wantLong ? (hi + InpStopBufferPoints * _Point) : (lo - InpStopBufferPoints * _Point);
                ComputeInitialSLTP(wantLong, trigger, sl, tp, InpRR_Trend);
                if (sl != 0 && tp != 0) {
                    double lots = 0;
                    if (PlaceStopOrder(wantLong, trigger, sl, tp, (wantLong ? "GAP_CONT_L" : "GAP_CONT_S"), lots, riskFactor)) {
                        return;
                    }
                }
                haveSig = false;
            }
        }
        // Gap Fade
        if (!haveSig && StrategyAllowed(ST_GAP_FADE) && GapFadeSignalUS500(wantLong)) {
            if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
                haveSig = true;
                g_curSetup = ST_GAP_FADE;
                entry = (wantLong ? g_tick.ask : g_tick.bid);
                ComputeInitialSLTP(wantLong, entry, sl, tp, InpRR_Balance);
                if (sl != 0 && tp != 0) {
                    double lots = 0;
                    if (OpenMarket(wantLong, sl, tp, (wantLong ? "GAP_FADE_L" : "GAP_FADE_S"), lots, riskFactor)) {
                        return;
                    }
                }
                haveSig = false;
            }
        }
    }

    // 3. OPEN DRIVE (Breakout de Tendencia)
    if (!haveSig && InpUseOpenDriveStrat && StrategyAllowed(ST_OPEN_DRIVE)) {
        double odEntry = 0, odStop = 0;
        if (OpenDriveSignal(wantLong, odEntry, odStop)) {
            if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
                if (AllowedAttempt(ST_BREAK, wantLong)) {
                    haveSig = true;
                    g_curSetup = ST_OPEN_DRIVE;

                    double R = MathAbs(odEntry - odStop);
                    double TP_OD = wantLong ? odEntry + 3.0 * R : odEntry - 3.0 * R;

                    double lots = 0;
                    if (PlaceStopOrder(wantLong, odEntry, odStop, TP_OD, (wantLong ? "OD_L" : "OD_S"), lots, riskFactor)) {
                        if (wantLong) DS.triedBreakLong = true;
                        else DS.triedBreakShort = true;
                        return;
                    }
                    haveSig = false;
                }
            }
        }
    }

    // 4. FADE STANDARD (Reversión a Valor)
    if (!haveSig && StrategyAllowed(ST_FADE)) {
        double fadeLevel = 0;
        bool fadeLong = false;
        if (FadeSignalEx(fadeLong, fadeLevel)) {
            if ((fadeLong && g_Perms.allowLong) || (!fadeLong && g_Perms.allowShort)) {
                g_curSetup = ST_FADE;
                wantLong = fadeLong;
                entry = (wantLong ? g_tick.ask : g_tick.bid);
                ComputeInitialSLTP(wantLong, entry, sl, tp, InpRR_Balance);
                if (sl != 0 && tp != 0) {
                    double lots = 0;
                    OpenMarket(wantLong, sl, tp, (wantLong ? "FADE_L" : "FADE_S"), lots, riskFactor);
                    return;
                }
            }
        }
    }
    
    // 5. BREAKOUT STANDARD (Si usas InpUseBreakoutStrat)
    if (!haveSig && InpUseBreakoutStrat && StrategyAllowed(ST_BREAK)) {
       double brkEntry = 0;
       if (BreakoutSignal(wantLong, brkEntry)) {
           if ((wantLong && g_Perms.allowLong) || (!wantLong && g_Perms.allowShort)) {
               if (AllowedAttempt(ST_BREAK, wantLong)) {
                   g_curSetup = ST_BREAK;
                   ComputeInitialSLTP(wantLong, brkEntry, sl, tp, InpRR_Trend);
                   
                   double lots = 0;
                   // Si es entrada a mercado:
                   OpenMarket(wantLong, sl, tp, (wantLong ? "BREAK_L" : "BREAK_S"), lots, riskFactor);
                   // Si prefieres stop order, usa PlaceStopOrder con brkEntry
                   
                   if (wantLong) DS.triedBreakLong = true; 
                   else DS.triedBreakShort = true;
               }
           }
       }
    }
}

// ==========================================================================
// [CORREGIDO: TRAILING ESTRUCTURAL (CON PROTECCIÓN DE LÍMITES)]
// ==========================================================================
double CalculateHVNtrail_Smart(double currentPrice, bool isLong) {
   // 1. Guardas de Seguridad Básicas
   if(vpBins <= 0 || ArraySize(volBins) == 0) return 0;
   if(VP_BinPointsPts <= 0) return 0; // Evitar división por cero
   
   // Validación de integridad del array
   if(ArraySize(volBins) < vpBins) return 0; 

   // 2. Calcular Volumen Promedio
   double sum = 0; int cnt = 0;
   for(int i=0; i<vpBins; i++){ 
       if(volBins[i] > 0){ sum += volBins[i]; cnt++; } 
   }
   double avgVol = (cnt > 0) ? sum/cnt : 0.0;
   if(avgVol <= 0) return 0;

   // 3. Encontrar el índice del precio actual
   int idxCur = (int)MathFloor((currentPrice - vpMin) / VP_BinPointsPts);
   
   // --- FIX CRÍTICO: CLAMPING (Límites del Array) ---
   // Si el precio está fuera del rango del perfil, lo ajustamos al borde más cercano.
   if(idxCur < 0) idxCur = 0;
   if(idxCur >= vpBins) idxCur = vpBins - 1; 
   // ------------------------------------------------

   // 4. Buffer de Respeto
   double respectBufferPts = 35.0; 
   int bufferBins = (int)(respectBufferPts * _Point / VP_BinPointsPts);
   if(bufferBins < 1) bufferBins = 1;

   if(isLong) {
       // Buscar HVN hacia abajo
       for(int i = idxCur - bufferBins; i >= 0; i--) {
           // Doble chequeo de seguridad
           if(i >= vpBins) continue; 
           
           if(volBins[i] > avgVol * 1.2) {
               double hvnPrice = vpMin + (i * VP_BinPointsPts);
               return hvnPrice - (10.0 * _Point); 
           }
       }
   } 
   else { // Short
       // Buscar HVN hacia arriba
       for(int i = idxCur + bufferBins; i < vpBins; i++) {
           // Doble chequeo de seguridad
           if(i < 0) continue; 
           
           if(volBins[i] > avgVol * 1.2) {
               double hvnPrice = vpMin + (i * VP_BinPointsPts);
               return hvnPrice + (10.0 * _Point); 
           }
       }
   }
   
   return 0; 
}

double CalculateATRtrail_Fast(double price, bool isLong){
   int handle = iATR(_Symbol, PERIOD_CURRENT, InpATRperiodTrail);
   if(handle == INVALID_HANDLE) return 0;
   
   double buf[1];
   if(CopyBuffer(handle, 0, 0, 1, buf) <= 0){ 
      IndicatorRelease(handle); 
      return 0; 
   }
   
   double atr = buf[0] * InpTrail_ATR_Mult;
   IndicatorRelease(handle);
   
   return isLong ? (price - atr) : (price + atr);
}

// [CORRECCIÓN PASO 1: Reemplaza toda la función OnTradeTransaction]
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &req, const MqlTradeResult &res)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   
   ulong deal = trans.deal; 
   if(deal == 0) return;
   
   if(!HistorySelect(TimeCurrent() - 86400 * 5, TimeCurrent())) return;

   if((string)HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) return;
   if((long)HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic) return;

   int entryType = (int)HistoryDealGetInteger(deal, DEAL_ENTRY);
   double profit = HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) + HistoryDealGetDouble(deal, DEAL_COMMISSION);

   // Bloque de ENTRADA
   if(entryType == DEAL_ENTRY_IN){
      // cooldown efectivo también cuando se activa un pending
      DS.lastOpenTime = TimeCurrent();
      DS.havePos = true;
   }

   // Bloque de SALIDA
   if(entryType == DEAL_ENTRY_OUT){
      DS.todayPnL += profit;

      // MODULE 6: Track last trade direction and result for clustering control
      long dealType = HistoryDealGetInteger(deal, DEAL_TYPE);
      // DEAL_TYPE_BUY on exit means closing a SELL, DEAL_TYPE_SELL on exit means closing a BUY
      g_lastTradeDirLong = (dealType == DEAL_TYPE_SELL);  // Closing a buy = was long
      g_lastTradeWasLoss = (profit < 0);
      g_lastTradeCloseTime = TimeCurrent();

      if(profit < 0){
         DS.consecLosses++;
         DS.lastLossTime = TimeCurrent();

         // MODULE 6: Escalating cooldown after consecutive losses
         // 2+ consecutive losses = double the cooldown (will be checked in CanOpen)
         if(DS.consecLosses >= 2) {
            Journal(StringFormat("ESCALATED COOLDOWN: %d consec losses, cooldown=120min", DS.consecLosses));
         }

         Journal(StringFormat("LOSS %.2f; consec=%d; today=%.2f", profit, DS.consecLosses, DS.todayPnL));

         if(DS.lastSetup == ST_BREAK){
             if(DS.isLong) DS.triedBreakLong = true;
             else DS.triedBreakShort = true;
         }
         if(DS.lastSetup == ST_RETEST){
             if(DS.isLong) DS.triedRetestLong = true;
             else DS.triedRetestShort = true;
         }
      } else {
         DS.consecLosses = 0;
         Journal(StringFormat("PROFIT %.2f; today=%.2f", profit, DS.todayPnL));
      }
   }
}

// ==========================================================================
// [INICIO BLOQUE INSTITUCIONAL - FUNCIONES CORE]
// Pegar esto al FINAL ABSOLUTO de tu archivo .mq5
// ==========================================================================

// --- MOTOR OFI CON MEMORIA (V41 IMPORT) ---
void OnBookEvent(const string &symbol) {
   if(symbol != _Symbol || !InpUseOFI_Filter || !g_OFI_Available) return;
   
   MqlBookInfo book[];
   if(!MarketBookGet(symbol, book)) return;
   if(ArraySize(book) == 0) return;

   // Lógica simplificada de OFI (Order Flow Imbalance)
   long best_bid_v=0; double best_bid_p=0;
   long best_ask_v=0; double best_ask_p=0;

   // Encontrar mejores precios y volúmenes
   for(int i=0; i<ArraySize(book); i++) {
      if((book[i].type == BOOK_TYPE_BUY || book[i].type == BOOK_TYPE_BUY_MARKET) && book[i].price > best_bid_p) {
         best_bid_p = book[i].price; best_bid_v = book[i].volume;
      }
      if((book[i].type == BOOK_TYPE_SELL || book[i].type == BOOK_TYPE_SELL_MARKET) && (best_ask_p == 0 || book[i].price < best_ask_p)) {
         best_ask_p = book[i].price; best_ask_v = book[i].volume;
      }
   }
   
   // Variables estáticas para comparar con el snapshot anterior
   static double prev_bid_p=0; static long prev_bid_v=0;
   static double prev_ask_p=0; static long prev_ask_v=0;

   if(prev_bid_p == 0) { // Primer tick
      prev_bid_p = best_bid_p; prev_bid_v = best_bid_v;
      prev_ask_p = best_ask_p; prev_ask_v = best_ask_v;
      return;
   }

   // Cálculo del cambio neto (e_n)
   double e_n = 0;
   if(best_bid_p > prev_bid_p)       e_n += (double)best_bid_v;
   else if(best_bid_p < prev_bid_p)  e_n -= (double)prev_bid_v;
   else                              e_n += (double)(best_bid_v - prev_bid_v);

   if(best_ask_p > prev_ask_p)       e_n += (double)prev_ask_v;
   else if(best_ask_p < prev_ask_p)  e_n -= (double)prev_ask_v;
   else                              e_n -= (double)(prev_ask_v - prev_ask_v);

   // >>> APLICACIÓN DE MEMORIA (DECAY) <<<
   g_OFI_Sum = (g_OFI_Sum * InpOFI_Decay) + e_n; 

   // Actualizar previos
   prev_bid_p = best_bid_p; prev_bid_v = best_bid_v;
   prev_ask_p = best_ask_p; prev_ask_v = best_ask_v;
}

// Helper para validar señales con OFI
// Helper para validar señales con OFI (CORREGIDO)
bool Institutional_OFI_Confirm(bool isLong) {
   if(!InpUseOFI_Filter) return true;
   // Error corregido: g_OFI_Accumulator -> g_OFI_Sum
   if(isLong) return (g_OFI_Sum > InpOFI_Threshold);
   else       return (g_OFI_Sum < -InpOFI_Threshold);
}

// 2. EJECUCIÓN ASÍNCRONA (Latencia Cero)
bool Institutional_OrderAsync(bool isLong, double slPoints, double tpPoints, string comment) {
   // Recalcular lotaje basado en volatilidad
   double lots = Institutional_ComputeLots(slPoints); 
   if(lots <= 0) return false;

   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};
   
   request.action = TRADE_ACTION_DEAL;
   request.symbol = _Symbol;
   request.volume = lots;
   request.type   = isLong ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   request.price  = isLong ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   
   // Calcular precios absolutos SL/TP
   double slPrice = 0, tpPrice = 0;
   if(slPoints > 0) slPrice = isLong ? request.price - slPoints*_Point : request.price + slPoints*_Point;
   if(tpPoints > 0) tpPrice = isLong ? request.price + tpPoints*_Point : request.price - tpPoints*_Point;

   request.sl = slPrice;
   request.tp = tpPrice;
   request.deviation = InpSlippage;
   request.magic  = InpMagic;
   request.comment = comment;
   request.type_filling = ORDER_FILLING_FOK; 

   // ENVÍO ASÍNCRONO usando OrderSend
   if(!OrderSend(request, result)) {
      Print("Order Send Failed: ", GetLastError(), " - ", result.comment);
      return false;
   }
   return true;
}

// ==========================================================================
// [MEJORA 3: VOLATILITY TARGETING ROBUSTO]
// ==========================================================================
double Institutional_ComputeLots(double stopPts) {
   // 1. Obtener ATR Diario (Volatilidad Real del Instrumento)
   double atrD1 = 0;
   int h = iATR(_Symbol, PERIOD_D1, 20); 
   double buf[1];
   if(CopyBuffer(h, 0, 0, 1, buf) > 0) atrD1 = buf[0];
   IndicatorRelease(h);
   
   if(atrD1 <= 0 || stopPts <= 0) return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   // 2. Definir tu "Volatilidad Objetivo" (En dólares)
   // Ejemplo: Quieres que cada operación impacte tu cuenta como si el ATR fuera de 40 puntos
   double targetPoints = InpATR_TargetPts; // Asegúrate de tener este input (ej. 40.0 para ES/US500)
   
   // 3. Factor de Ajuste (Scalar)
   // Si el ATR actual es 80 (muy volátil), el scalar será 0.5 (mitad de lote).
   // Si el ATR actual es 20 (muy lento), el scalar será 2.0 (doble lote).
   double volScalar = targetPoints / (atrD1 / _Point);
   
   // Caps de seguridad para no sobre-apalancar
   volScalar = MathMin(volScalar, 1.5); // Nunca más de 1.5x lo normal
   volScalar = MathMax(volScalar, 0.5); // Nunca menos de 0.5x lo normal

   // 4. Calcular Riesgo Monetario Base
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * (InpRiskPercent / 100.0);
   
   // 5. Aplicar el Scalar al dinero arriesgado
   double adjustedRiskMoney = riskMoney * volScalar;
   
   // Cap absoluto de dinero
   if(InpMaxMoneyPerTrade > 0.0) adjustedRiskMoney = MathMin(adjustedRiskMoney, InpMaxMoneyPerTrade);

   // Cálculo estándar de lotes
   double tickVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double riskPerLot = (stopPts * _Point / tickSize) * tickVal;
   
   double lots = adjustedRiskMoney / riskPerLot;
   
   // Normalización
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   lots = MathFloor(lots / step) * step;
   
   return MathMax(lots, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
}

// 4. PERFIL DE VOLUMEN INCREMENTAL O(1)
void ResetVolumeProfile() {
    ArrayFree(g_VolMap);
    ArrayResize(g_VolMap, 60000); 
    ArrayInitialize(g_VolMap, 0.0);
    // IMPORTANTE: BasePrice es el precio que corresponde al índice central, no al 0.
    g_VolMapBasePrice = SymbolInfoDouble(_Symbol, SYMBOL_BID); 
}

// 4. PERFIL DE VOLUMEN INCREMENTAL O(1) - ROBUSTECIDO
void UpdateIncrementalVP() {
    MqlTick tick;
    if(!SymbolInfoTick(_Symbol, tick)) return;

    // Solo procesar si hay volumen real o cambio de precio
    if((tick.flags & (TICK_FLAG_BUY|TICK_FLAG_SELL)) == 0 && tick.volume == 0) return;

    double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    if(tickSize <= 0) return;

    // Lógica de centrado dinámico (Safety Mechanism)
    // Si el precio se aleja demasiado de la base, reseteamos el mapa para evitar OutOfBounds
    // En un sistema HFT real usaríamos un Ring Buffer, pero esto es más seguro para MQL5.
    double deviation = MathAbs(tick.last - g_VolMapBasePrice);
    double maxDist   = (ArraySize(g_VolMap) / 2.0) * tickSize; 

    if(deviation >= maxDist) {
        Print("ADVERTENCIA: Precio fuera de rango del VolMap. Recentrando mapa.");
        ResetVolumeProfile(); // Recalcula BasePrice al precio actual
        return; // Perdemos el tick actual, pero salvamos el sistema
    }

    long rawIdx = (long)MathRound((tick.last - g_VolMapBasePrice) / tickSize);
    
    // Offset para centrar el precio base en la mitad del array
    int centerOffset = ArraySize(g_VolMap) / 2; 
    int idx = (int)rawIdx + centerOffset;

    if(idx >= 0 && idx < ArraySize(g_VolMap)) {
        double vol = (tick.volume_real > 0 ? tick.volume_real : (double)tick.volume);
        g_VolMap[idx] += vol;
    }
}

// 5. AMT: REGLA DEL 80%
bool Institutional_Rule80(bool &isLong) {
   if(!InpUseRule80 || !DS.prevVAok) return false;
   
   double openDay = iOpen(_Symbol, PERIOD_D1, 0);
   bool openAbove = openDay > DS.prevVA.VAH;
   bool openBelow = openDay < DS.prevVA.VAL;
   
   if(!openAbove && !openBelow) return false; // Abrió dentro
   
   // Chequear aceptación (2 velas M30 cerrando dentro)
   int accepted = 0;
   for(int i=1; i<=3; i++) { // Últimas 3 velas cerradas
      double c = iClose(_Symbol, PERIOD_M30, i);
      if(c < DS.prevVA.VAH && c > DS.prevVA.VAL) accepted++;
      else accepted = 0; // Deben ser consecutivas
   }
   
   if(accepted >= 2) {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(openAbove && bid > DS.prevVA.POC) { isLong = false; return true; } // Short hacia POC/VAL
      if(openBelow && bid < DS.prevVA.POC) { isLong = true; return true; }  // Long hacia POC/VAH
   }
   return false;
}
// ==========================================================================
// [FIN BLOQUE INSTITUCIONAL]
// ==========================================================================

// ==========================================================================
// GESTOR DE SALIDA "ESCALERA" (CORREGIDO - PUNTOS REALES)
// ==========================================================================
void ManagePosition_Ladder() {
   if(!PositionSelect(_Symbol)) return;
   
   // 1. CIERRE POR TIEMPO (Fin de Sesión)
   if(TimeCurrent() >= DS.sessionEndDT - 600) { 
       trade.PositionClose(_Symbol);
       return;
   }

   double entry = PositionGetDouble(POSITION_PRICE_OPEN);
   double sl    = PositionGetDouble(POSITION_SL);
   double tp    = PositionGetDouble(POSITION_TP);
   double curr  = PositionGetDouble(POSITION_PRICE_CURRENT);
   long type    = PositionGetInteger(POSITION_TYPE);
   
   // Calcular Riesgo (R) en Precio Absoluto
   double riskDist = 0.0;
   if(DS.posRiskPts > 0) riskDist = DS.posRiskPts * _Point; 
   else riskDist = 500 * _Point; 

   // Calcular Ganancia en Precio Absoluto
   double profitAbs = (type == POSITION_TYPE_BUY) ? (curr - entry) : (entry - curr);
   
   // --- CORRECCIÓN CRÍTICA ---
   // Usamos el Input directamente como Puntos/Dólares completos.
   // Si InpBE_BufferPoints es 5.0, aseguramos 5.00 USD de movimiento.
   double bufferPrice = InpBE_BufferPoints; 

   double newSL = 0.0;
   bool modify = false;

   // 2. LÓGICA DE ESCALERA
   if(type == POSITION_TYPE_BUY) {
      // NIVEL 1: Break-Even (Si ganamos X veces el riesgo)
      if(!DS.breakEvenSet && profitAbs >= (InpBE_RMultiple * riskDist)) {
         newSL = entry + bufferPrice; // Suma directa (Sin _Point)
         
         // Solo mover si sube el SL y el precio actual está lejos (buffer + 2 pts)
         if(newSL > sl && curr > newSL + 2.0) { 
            modify = true; 
            DS.breakEvenSet = true; 
         }
      }
      // NIVEL 2: Trailing de Seguridad (Si ganamos 2 veces el riesgo)
      else if(profitAbs >= 2.0 * riskDist) {
         // Trailing Stop a 1R de distancia
         double proposedSL = curr - riskDist; 
         if(proposedSL > sl) {
            newSL = proposedSL;
            modify = true;
         }
      }
   }
   else if(type == POSITION_TYPE_SELL) {
      // NIVEL 1: Break-Even
      if(!DS.breakEvenSet && profitAbs >= (InpBE_RMultiple * riskDist)) {
         newSL = entry - bufferPrice; // Resta directa (Sin _Point)
         
         if((sl == 0 || newSL < sl) && curr < newSL - 2.0) { 
            modify = true; 
            DS.breakEvenSet = true; 
         }
      }
      // NIVEL 2: Trailing de Seguridad
      else if(profitAbs >= 2.0 * riskDist) {
         double proposedSL = curr + riskDist; 
         if(sl == 0 || proposedSL < sl) {
            newSL = proposedSL;
            modify = true;
         }
      }
   }

   if(modify && newSL != 0) {
      trade.PositionModify(_Symbol, newSL, tp);
   }
}
// ==========================================================================
// [LÓGICA DEL GOBERNADOR DE RÉGIMEN - INSTITUTIONAL GRADE]
// ==========================================================================
void UpdateMarketRegime() {
   static datetime lastDay = 0;
   if(DayStart(TimeCurrent()) != lastDay) {
      g_RegimeLocked = false;
      g_CurrentRegime = REGIME_WAITING;
      g_MaxEquityToday = AccountInfoDouble(ACCOUNT_BALANCE); // Reset Equity Guard
      lastDay = DayStart(TimeCurrent());
   }

   if(!DS.prevVAok || !DS.IB_ready) {
      g_CurrentRegime = REGIME_WAITING;
      ResetPermissions();
      return;
   }
   
   // Si está bloqueado, mantenemos el rumbo (Sticky Trend)
   if(g_RegimeLocked) { ApplyRegimePermissions(); return; }

   double openPrice = iOpen(_Symbol, PERIOD_D1, 0); 
   double closeM5_1 = iClose(_Symbol, PERIOD_M5, 1); 
   double closeM5_2 = iClose(_Symbol, PERIOD_M5, 2); 
   
   // --- 1. CONTEXTO DE VALOR (AMT) ---
   bool openAboveVA = openPrice > DS.prevVA.VAH;
   bool openBelowVA = openPrice < DS.prevVA.VAL;
   bool openInsideVA = !openAboveVA && !openBelowVA;
   
   // --- 2. ACEPTACIÓN DE TIEMPO ---
   // Exigimos X velas cerradas fuera del IB
   int candlesOutUp = 0; int candlesOutDn = 0;
   for(int i=1; i<=InpRegimeConfirmCandles; i++) {
      if(iClose(_Symbol, PERIOD_M5, i) > DS.IB_high) candlesOutUp++;
      if(iClose(_Symbol, PERIOD_M5, i) < DS.IB_low)  candlesOutDn++;
   }
   bool acceptAboveIB = (candlesOutUp >= InpRegimeConfirmCandles);
   bool acceptBelowIB = (candlesOutDn >= InpRegimeConfirmCandles);
   
   // --- 3. CONFIRMACIÓN DE VOLATILIDAD (ATR) ---
   double atr = 0; double buf[1];
   if(CopyBuffer(hATR, 0, 0, 1, buf) > 0) atr = buf[0];
   if(atr == 0) atr = 50*_Point;
   
   // El precio debe haberse alejado del IB al menos 0.5 ATR (Expansión real)
   bool expandedUp = (closeM5_1 > DS.IB_high + (atr * InpTrendThresholdATR));
   bool expandedDn = (closeM5_1 < DS.IB_low  - (atr * InpTrendThresholdATR));

   bool priceInsideIB = !acceptAboveIB && !acceptBelowIB;

   // --- STATE MACHINE ---
   
   // A. TENDENCIA ALCISTA (Contexto + Tiempo + Volatilidad)
   if(openAboveVA && acceptAboveIB && expandedUp) {
      g_CurrentRegime = REGIME_TREND_UP;
      g_RegimeLocked = true; 
   }
   // B. TENDENCIA BAJISTA
   else if(openBelowVA && acceptBelowIB && expandedDn) {
      g_CurrentRegime = REGIME_TREND_DN;
      g_RegimeLocked = true; 
   }
   // C. ROTACIÓN
   else if(openInsideVA && priceInsideIB) {
      g_CurrentRegime = REGIME_ROTATION;
   }
   // D. NEUTRAL
   else {
      g_CurrentRegime = REGIME_NEUTRAL;
   }
   
   ApplyRegimePermissions();
}

void ResetPermissions() {
   g_Perms.allowLong = true; g_Perms.allowShort = true;
   g_Perms.allowBreakout = true; g_Perms.allowFade = true;
   g_Perms.allowContinuation = true; g_Perms.riskScale = 1.0;
}

void ApplyRegimePermissions() {
   ResetPermissions();

   switch(g_CurrentRegime) {
      case REGIME_TREND_UP:
         g_Perms.allowShort = false;        
         g_Perms.allowFade  = false;        
         g_Perms.allowBreakout = true;      
         g_Perms.allowContinuation = true;  
         g_Perms.riskScale = 1.0; 
         break;

      case REGIME_TREND_DN:
         g_Perms.allowLong = false;         
         g_Perms.allowFade = false;         
         g_Perms.allowBreakout = true;
         g_Perms.allowContinuation = true;
         g_Perms.riskScale = 1.0; 
         break;

      case REGIME_ROTATION:
         g_Perms.allowBreakout = false;     
         g_Perms.allowContinuation = false; 
         g_Perms.allowFade = true;          
         g_Perms.riskScale = 1.0; 
         break;

      case REGIME_NEUTRAL: // INCERTIDUMBRE
         g_Perms.allowBreakout = false;     
         g_Perms.allowContinuation = false; 
         g_Perms.allowFade = true; // Scalping corto          
         g_Perms.riskScale = 0.5;  // MITAD DE RIESGO
         break;
         
      case REGIME_WAITING:
         g_Perms.allowLong = false; g_Perms.allowShort = false;
         break;
   }
}

// --- EQUITY TRAILING STOP (CORREGIDO) ---
void CheckEquityGuard() {
   if(!InpUseEquityTrail) return;
   
   // CORRECCIÓN: Usar hardStopped (minúscula)
   if(DS.hardStopped) return; 

   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(g_MaxEquityToday == 0) g_MaxEquityToday = currentEquity;
   if(currentEquity > g_MaxEquityToday) g_MaxEquityToday = currentEquity;
   
   double ddPercent = (g_MaxEquityToday - currentEquity) / g_MaxEquityToday * 100.0;
   
   if(ddPercent >= InpEquityTrailPct) {
       Print(">>> EQUITY TRAIL HIT: Cerrando todo por protección de ganancias.");
       
       // CORRECCIÓN: Usar hardStopped (minúscula)
       DS.hardStopped = true; 
       
       // Cierre de emergencia
       if(PositionSelect(_Symbol)) trade.PositionClose(_Symbol);
       CancelStalePendings();
   }
}

// --- OPTIMIZACIÓN DE BARRA NUEVA ---
bool IsNewBar(ENUM_TIMEFRAMES tf) {
   static datetime lastBar = 0;
   datetime curBar = iTime(_Symbol, tf, 0);
   if(lastBar != curBar) { lastBar = curBar; return true; }
   return false;
 }

// ==========================================================================
// [CORRECCIÓN CRÍTICA: OPEN DRIVE ELITISTA V2 - ASIMÉTRICO]
// ==========================================================================
bool OpenDriveSignal(bool &wantLong, double &entry, double &stop) {
   // 1. Filtro de Tiempo: Solo primeros 30 minutos (Ventana estricta)
   if(TimeCurrent() < DS.sessionStartDT) return false;
   if(TimeCurrent() > DS.sessionStartDT + 30 * 60) return false;

   // 2. REQUISITO DALTON 1: Ruptura del Overnight (ON)
   if(!DS.ON_ready) return false; 

   double curPrice = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / 2.0;
   
   bool breakONH = (curPrice > DS.ON_high);
   bool breakONL = (curPrice < DS.ON_low);

   if(!breakONH && !breakONL) return false; // Estamos rotando, no hay Drive.

   // 3. REQUISITO DE VOLUMEN (Energía)
   long volNow = iVolume(_Symbol, PERIOD_M5, 0);
   if(volNow < 100) volNow = iVolume(_Symbol, PERIOD_M5, 1); 
   
   // Media móvil simple de volumen de las últimas 10 velas
   double volAvg = 0;
   for(int k=1; k<=10; k++) volAvg += (double)iVolume(_Symbol, PERIOD_M5, k);
   volAvg /= 10.0;
   
   if(volNow < volAvg * 1.5) return false; // Falta energía/convicción

   // 4. CONFIGURACIÓN ASIMÉTRICA (AQUÍ ESTÁ LA CLAVE DEL ÉXITO)
   if(breakONH) {
       // --- FILTRO SUPREMO PARA LARGOS: GAP & GO ---
       // El 90% de las pérdidas vienen de comprar rupturas que reingresan.
       // EXIGIMOS: Apertura del día > Máximo de Ayer.
       double yHigh = iHigh(_Symbol, PERIOD_D1, 1);
       double dayOpen = iOpen(_Symbol, PERIOD_D1, 0);
       
       // Si abrimos DENTRO del rango de ayer, PROHIBIDO comprar Open Drive.
       // (Solo permitimos drives si el mercado ya demostró fuerza abriendo con Gap).
       if(dayOpen <= yHigh) return false; 

       wantLong = true;
       entry = DS.ON_high + InpStopBufferPoints * _Point; 
       stop  = DS.ON_low; 
       
       // Protección de stop gigante
       double risk = entry - stop;
       if(risk > 4000*_Point) stop = entry - 2000*_Point; 
   } 
   else {
       // REVERSIÓN: Quitamos el "Escudo Taurino". 
       // Permitimos vender la ruptura del Overnight Low SIEMPRE que haya volumen,
       // sin importar si abrimos por encima del VAH. El pánico es rentable.
       
       wantLong = false;
       entry = DS.ON_low - InpStopBufferPoints * _Point;
       stop  = DS.ON_high;
       
       double risk = stop - entry;
       if(risk > 4000*_Point) stop = entry + 2000*_Point;
   }
   
   return true;
}

// [MODIFICACIÓN 2: REDUCCIÓN DE RIESGO INICIAL]
double DynRiskPercent_Sqrt()
{
   if(!InpUseDynRisk && !InpUseVolTargetSqrt) return InpRiskPercent;

   // Obtener ATR actual (Diario, 20 periodos)
   int h = iATR(_Symbol, PERIOD_D1, 20);
   if(h == INVALID_HANDLE) return InpRiskPercent;

   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(h, 0, 0, 1, buf) <= 0){
      IndicatorRelease(h);
      return InpRiskPercent;
   }
   double atrCurrent = buf[0];
   IndicatorRelease(h);

   if(atrCurrent <= 0) return InpRiskPercent;

   double atrPts = atrCurrent / _Point;

   // Ratio: ATR objetivo / ATR actual
   double ratio = InpATR_TargetPts / atrPts;
   ratio = MathMax(0.25, MathMin(4.0, ratio)); 

   // APLICAR RAÍZ CUADRADA
   double risk = InpRiskPercent * MathSqrt(ratio);

   // --- LÓGICA DE AMORTIGUACIÓN DE APERTURA ---
   // Los primeros trades del día suelen ser los más peligrosos (ruido/trampas)
   if(DS.tradesToday == 0) risk *= 0.45;      // 1er trade: 45% del riesgo calculado
   else if(DS.tradesToday == 1) risk *= 0.70; // 2do trade: 70% del riesgo calculado
   // A partir del 3ero, riesgo completo (si el mercado confirma dirección)

   // Caps configurables
   risk = MathMax(InpVolTarget_MinScale * InpRiskPercent, MathMin(InpVolTarget_MaxScale * InpRiskPercent, risk));
   
   // Respetar riesgo mínimo absoluto
   return MathMax(risk, InpMinRiskPct);
}

// Función para obtener y ordenar todos los niveles clave
void GetQuantitativeLevels(QLevel &outLevels[]) {
   ArrayFree(outLevels);
   
   // 1. Niveles Diarios (PDH, PDL)
   double pdh = iHigh(_Symbol, PERIOD_D1, 1);
   double pdl = iLow (_Symbol, PERIOD_D1, 1);
   AddLevel(outLevels, pdh, "PDH");
   AddLevel(outLevels, pdl, "PDL");
   
   // 2. Niveles Semanales (PWH, PWL)
   double pwh = iHigh(_Symbol, PERIOD_W1, 1);
   double pwl = iLow (_Symbol, PERIOD_W1, 1);
   AddLevel(outLevels, pwh, "PWH");
   AddLevel(outLevels, pwl, "PWL");
   
   // 3. Perfil de Valor Previo (PVAL, PVAH, PPOC, PRTH_H, PRTH_L)
   if(DS.prevVAok) {
      AddLevel(outLevels, DS.prevVA.VAH, "PVAH");
      AddLevel(outLevels, DS.prevVA.VAL, "PVAL");
      AddLevel(outLevels, DS.prevVA.POC, "PPOC");
      AddLevel(outLevels, DS.prevVA.High, "PRTH_H"); // High de la sesión previa
      AddLevel(outLevels, DS.prevVA.Low,  "PRTH_L"); // Low de la sesión previa
   }
   
   // 4. Overnight (ONH, ONL) - Si están listos
   if(DS.ON_ready) {
      AddLevel(outLevels, DS.ON_high, "ONH");
      AddLevel(outLevels, DS.ON_low,  "ONL");
   }
   
   // Ordenar de Menor a Mayor precio (Bubble sort simple para pocos elementos)
   int n = ArraySize(outLevels);
   for(int i=0; i<n-1; i++) {
      for(int j=0; j<n-i-1; j++) {
         if(outLevels[j].price > outLevels[j+1].price) {
            QLevel temp = outLevels[j];
            outLevels[j] = outLevels[j+1];
            outLevels[j+1] = temp;
         }
      }
   }
}

// [CORRECCIÓN 4: AddLevel]
void AddLevel(QLevel &arr[], double price, string tag) {
   if(price <= 0) return;
   int n = ArraySize(arr);
   // Evitar duplicados muy cercanos (filtro de 5 puntos)
   for(int i=0; i<n; i++) {
      if(MathAbs(arr[i].price - price) < 5*_Point) return; 
   }
   ArrayResize(arr, n+1);
   arr[n].price = price;
   arr[n].tag   = tag;
}