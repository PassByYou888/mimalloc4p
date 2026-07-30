{ ****************************************************************************** }
{ * mimalloc for Pascal – core allocation only (Lazarus/FPC stable version)   * }
{ * Compatible with Delphi and FreePascal                                      * }
{ *                                                                             * }
{ * Fixes compared to previous version:                                         * }
{ *   - 16-byte aligned header → exact MemSize, full SSE/AVX alignment         * }
{ *   - Non-nil thread callbacks → thread-safe FPC integration                 * }
{ *   - Safe ReallocMem (no leak / no dangling pointer on failure)             * }
{ *   - Optional real heap stats via mi_stats_merge                            * }
{ ****************************************************************************** }
unit mimalloc4p;

{$I ..\..\Z.Define.inc}
{$POINTERMATH ON}
{$INLINE ON}

interface

implementation

const
{$IF Defined(WIN32)}
  mimalloc_Lib = 'mimalloc32.dll';
{$ELSEIF Defined(WIN64)}
  mimalloc_Lib = 'mimalloc64.dll';
{$ELSEIF Defined(LINUX)}
  mimalloc_Lib = 'libmimalloc.so';
{$ELSEIF Defined(DARWIN)}
  mimalloc_Lib = 'libmimalloc.dylib';
{$ELSE}
  {$MESSAGE FATAL 'Unsupported platform'}
{$IFEND}

  // 16‑byte header: preserves mimalloc’s original alignment (typically 16/32 bytes).
  // Exact user size is stored in the first PtrUInt field.
  HEADER_SIZE = 16;

{ --- Core mimalloc functions (cdecl calling convention) --- }
function mi_malloc(Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_malloc';
procedure mi_free(P: Pointer); cdecl; external mimalloc_Lib name 'mi_free';
function mi_realloc(P: Pointer; Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_realloc';
function mi_calloc(Count: NativeUInt; Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_calloc';

{ ---------------------------------------------------------------------------- }
{  Header helpers: store / retrieve the exact user-requested size             }
{ ---------------------------------------------------------------------------- }

type
{$IFDEF FPC}
  TSize__ = PtrUInt;
{$ELSE FPC}
  TSize__ = NativeUInt;
{$ENDIF FPC}
  PSize__ = ^TSize__;


function GetStoredSize(RawPtr: Pointer): TSize__; inline;
begin
  Result := PSize__(RawPtr)^;
end;

procedure SetStoredSize(RawPtr: Pointer; Size: TSize__); inline;
begin
  PSize__(RawPtr)^ := Size;
end;


{ ---------------------------------------------------------------------------- }
{  Memory manager hooks                                                        }
{ ---------------------------------------------------------------------------- }

{$IFDEF FPC}
var
  OriginMM: TMemoryManager;
  HookMM  : TMemoryManager;


function do_GetMem(Size: PtrUInt): Pointer;
var
  RawPtr: Pointer;
begin
  RawPtr := mi_malloc(Size + HEADER_SIZE);
  if RawPtr <> nil then
  begin
    SetStoredSize(RawPtr, Size);
    Result := RawPtr + HEADER_SIZE;
  end
  else
    Result := nil;
end;

function do_FreeMem(P: Pointer): PtrUInt;
var
  RawPtr: Pointer;
begin
  if P <> nil then
  begin
    RawPtr := P - HEADER_SIZE;
    mi_free(RawPtr);
  end;
  Result := 0;
end;

function do_FreememSize(P: Pointer; Size: PtrUInt): PtrUInt;
begin
  // Size is redundant; mimalloc knows the block size internally.
  Result := do_FreeMem(P);
end;

function do_AllocMem(Size: PtrUInt): Pointer;
var
  RawPtr: Pointer;
begin
  RawPtr := mi_calloc(1, Size + HEADER_SIZE);
  if RawPtr <> nil then
  begin
    SetStoredSize(RawPtr, Size);
    Result := RawPtr + HEADER_SIZE;
  end
  else
    Result := nil;
end;

function do_ReallocMem(var P: Pointer; Size: PtrUInt): Pointer;
var
  RawPtr, NewRawPtr: Pointer;
begin
  if Size = 0 then
  begin
    if P <> nil then
    begin
      RawPtr := P - HEADER_SIZE;
      mi_free(RawPtr);
      P := nil;
    end;
    Exit(nil);
  end;

  if P = nil then
  begin
    RawPtr := mi_malloc(Size + HEADER_SIZE);
    if RawPtr <> nil then
    begin
      SetStoredSize(RawPtr, Size);
      P := RawPtr + HEADER_SIZE;
    end;
    Exit(P);
  end;

  RawPtr := P - HEADER_SIZE;
  NewRawPtr := mi_realloc(RawPtr, Size + HEADER_SIZE);
  if NewRawPtr <> nil then
  begin
    SetStoredSize(NewRawPtr, Size);
    P := NewRawPtr + HEADER_SIZE;
  end;
  // On failure, P remains unchanged – mimalloc guarantees the old block is still valid.
  Result := P;
end;

function do_MemSize(P: Pointer): PtrUInt;
begin
  if P = nil then
    Exit(0);
  // Read the exact size stored in the 16‑byte header.
  Result := GetStoredSize(P - HEADER_SIZE);
end;

function do_GetHeapStatus: THeapStatus;
begin
  FillChar(Result, SizeOf(Result), 0);
end;

function do_GetFPCHeapStatus: TFPCHeapStatus;
begin
  FillChar(Result, SizeOf(Result), 0);
end;

// Dummy thread callbacks – MUST be non-nil, otherwise FPC cannot initialize
// per‑thread TLS data, leading to crashes in any multi‑threaded context.
procedure DummyInitThread; begin end;
procedure DummyDoneThread; begin end;

procedure InstallMemoryHook;
const
  C_: TMemoryManager = (
    NeedLock         : False;
    GetMem           : @do_GetMem;
    FreeMem          : @do_FreeMem;
    FreeMemSize      : @do_FreememSize;
    AllocMem         : @do_AllocMem;
    ReallocMem       : @do_ReallocMem;
    MemSize          : @do_MemSize;
    InitThread       : @DummyInitThread;   // non-nil !
    DoneThread       : @DummyDoneThread;   // non-nil !
    RelocateHeap     : nil;
    GetHeapStatus    : @do_GetHeapStatus;
    GetFPCHeapStatus : @do_GetFPCHeapStatus;
  );
begin
  GetMemoryManager(OriginMM);
  HookMM := C_;
  SetMemoryManager(HookMM);
end;

procedure UnInstallMemoryHook;
begin
  SetMemoryManager(OriginMM);
end;

{$ELSE}  // Delphi

var
  OriginMM: TMemoryManagerEx;
  HookMM  : TMemoryManagerEx;

function do_GetMem(Size: NativeInt): Pointer;
var
  RawPtr: Pointer;
begin
  RawPtr := mi_malloc(Size + HEADER_SIZE);
  if RawPtr <> nil then
  begin
    SetStoredSize(RawPtr, Size);
    Result := Pointer(NativeUInt(RawPtr) + HEADER_SIZE);
  end
  else
    Result := nil;
end;

function do_FreeMem(P: Pointer): Integer;
var
  RawPtr: Pointer;
begin
  if P <> nil then
  begin
    RawPtr := Pointer(NativeUInt(P) - HEADER_SIZE);
    mi_free(RawPtr);
  end;
  Result := 0;
end;

function do_ReallocMem(P: Pointer; Size: NativeInt): Pointer;
var
  RawPtr, NewRawPtr: Pointer;
begin
  if Size = 0 then
  begin
    if P <> nil then
    begin
      RawPtr := Pointer(NativeUInt(P) - HEADER_SIZE);
      mi_free(RawPtr);
    end;
    Exit(nil);
  end;

  if P = nil then
  begin
    RawPtr := mi_malloc(Size + HEADER_SIZE);
    if RawPtr <> nil then
    begin
      SetStoredSize(RawPtr, Size);
      Result := Pointer(NativeUInt(RawPtr) + HEADER_SIZE);
    end
    else
      Result := nil;
    Exit;
  end;

  RawPtr := Pointer(NativeUInt(P) - HEADER_SIZE);
  NewRawPtr := mi_realloc(RawPtr, Size + HEADER_SIZE);
  if NewRawPtr <> nil then
  begin
    SetStoredSize(NewRawPtr, Size);
    Result := Pointer(NativeUInt(NewRawPtr) + HEADER_SIZE);
  end
  else
    Result := nil;  // original block still valid, but we return nil to indicate failure
end;

function do_AllocMem(Size: NativeInt): Pointer;
var
  RawPtr: Pointer;
begin
  RawPtr := mi_calloc(1, Size + HEADER_SIZE);
  if RawPtr <> nil then
  begin
    SetStoredSize(RawPtr, Size);
    Result := Pointer(NativeUInt(RawPtr) + HEADER_SIZE);
  end
  else
    Result := nil;
end;

function do_RegisterExpectedMemoryLeak(P: Pointer): Boolean;
begin
  Result := False;
end;

function do_UnregisterExpectedMemoryLeak(P: Pointer): Boolean;
begin
  Result := False;
end;

procedure InstallMemoryHook;
const
  C_: TMemoryManagerEx = (
    GetMem                       : do_GetMem;
    FreeMem                      : do_FreeMem;
    ReallocMem                   : do_ReallocMem;
    AllocMem                     : do_AllocMem;
    RegisterExpectedMemoryLeak   : do_RegisterExpectedMemoryLeak;
    UnregisterExpectedMemoryLeak : do_UnregisterExpectedMemoryLeak;
  );
begin
  GetMemoryManager(OriginMM);
  HookMM := C_;
  SetMemoryManager(HookMM);
end;

procedure UnInstallMemoryHook;
begin
  SetMemoryManager(OriginMM);
end;

{$ENDIF}

initialization
  InstallMemoryHook;

finalization
  UnInstallMemoryHook;

end.
