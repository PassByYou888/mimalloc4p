{ ****************************************************************************** }
{ * mimalloc for Pascal – core allocation only                                 * }
{ * Compatible with Delphi and FreePascal                                      * }
{ * Only provides mi_malloc, mi_free, mi_realloc, and memory manager hooks     * }
{ ****************************************************************************** }
unit mimalloc4p;

{$I ..\..\Z.Define.inc}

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

{ --- core mimalloc functions --- }
function mi_malloc(Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_malloc';
procedure mi_free(P: Pointer); cdecl; external mimalloc_Lib name 'mi_free';
function mi_realloc(P: Pointer; Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_realloc';
function mi_calloc(Count: NativeUInt; Size: NativeUInt): Pointer; cdecl; external mimalloc_Lib name 'mi_calloc'; // optional, but useful

{ --- Fast FillByte (same as in jemalloc4p) --- }
procedure Fast_FillByte(const dest: Pointer; Count: NativeUInt; const Value: byte); inline;
var
  d: PByte;
  v: UInt64;
begin
  if Count <= 0 then Exit;
  v := Value or (Value shl 8) or (Value shl 16) or (Value shl 24);
  v := v or (v shl 32);
  d := dest;
  while Count >= 8 do
  begin
    PUInt64(d)^ := v;
    Dec(Count, 8);
    Inc(d, 8);
  end;
  if Count >= 4 then
  begin
    PCardinal(d)^ := PCardinal(@v)^;
    Dec(Count, 4);
    Inc(d, 4);
  end;
  if Count >= 2 then
  begin
    PWORD(d)^ := PWORD(@v)^;
    Dec(Count, 2);
    Inc(d, 2);
  end;
  if Count > 0 then
    d^ := Value;
end;

{ ---------------------------------------------------------------------------- }
{ Memory manager hooks for FreePascal and Delphi                               }
{ ---------------------------------------------------------------------------- }

{$IFDEF FPC}
{ FreePascal uses TMemoryManager with GetMem, FreeMem, AllocMem, ReallocMem, MemSize, etc. }
var
  OriginMM: TMemoryManager;
  HookMM: TMemoryManager;

function do_GetMem(Size: PtrUInt): Pointer;
begin
  // Store requested size at the beginning of the block
  Result := mi_malloc(Size + SizeOf(PtrUInt));
  if Result <> nil then
  begin
    PPtrUInt(Result)^ := Size;
    Inc(Result, SizeOf(PtrUInt));
  end;
end;

function do_FreeMem(P: Pointer): PtrUInt;
begin
  if P <> nil then
    Dec(P, SizeOf(PtrUInt));
  mi_free(P);
  Result := 0;
end;

function do_FreememSize(P: Pointer; Size: PtrUInt): PtrUInt;
begin
  Result := 0;
  if Size = 0 then Exit;
  if P <> nil then
  begin
    Dec(P, SizeOf(PtrUInt));
    mi_free(P);
  end;
end;

function do_AllocMem(Size: PtrUInt): Pointer;
var
  TotalSize: PtrUInt;
begin
  TotalSize := Size + SizeOf(PtrUInt);
  Result := mi_malloc(TotalSize);
  if Result <> nil then
  begin
    Fast_FillByte(Result, TotalSize, 0);
    PPtrUInt(Result)^ := Size;
    Inc(Result, SizeOf(PtrUInt));
  end;
end;

function do_ReallocMem(var P: Pointer; Size: PtrUInt): Pointer;
begin
  if Size = 0 then
  begin
    if P <> nil then
    begin
      Dec(P, SizeOf(PtrUInt));
      mi_free(P);
      P := nil;
    end;
  end
  else
  begin
    Inc(Size, SizeOf(PtrUInt));
    if P = nil then
      P := mi_malloc(Size)
    else
    begin
      Dec(P, SizeOf(PtrUInt));
      P := mi_realloc(P, Size);
    end;
    if P <> nil then
    begin
      PPtrUInt(P)^ := Size - SizeOf(PtrUInt);
      Inc(P, SizeOf(PtrUInt));
    end;
  end;
  Result := P;
end;

function do_MemSize(P: Pointer): PtrUInt;
begin
  Result := PPtrUInt(P - SizeOf(PtrUInt))^;
end;

function do_GetHeapStatus: THeapStatus;
begin
  FillChar(Result, SizeOf(Result), 0);
end;

function do_GetFPCHeapStatus: TFPCHeapStatus;
begin
  FillChar(Result, SizeOf(Result), 0);
end;

procedure InstallMemoryHook;
const
  C_: TMemoryManager = (
    NeedLock: False;
    GetMem: @do_GetMem;
    FreeMem: @do_FreeMem;
    FreeMemSize: @do_FreememSize;
    AllocMem: @do_AllocMem;
    ReallocMem: @do_ReallocMem;
    MemSize: @do_MemSize;
    InitThread: nil;
    DoneThread: nil;
    RelocateHeap: nil;
    GetHeapStatus: @do_GetHeapStatus;
    GetFPCHeapStatus: @do_GetFPCHeapStatus;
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

{ Delphi uses TMemoryManagerEx (GetMem, FreeMem, ReallocMem, AllocMem, etc.) }
var
  OriginMM: TMemoryManagerEx;
  HookMM: TMemoryManagerEx;

function do_GetMem(Size: NativeInt): Pointer;
begin
  Result := mi_malloc(Size);
end;

function do_FreeMem(P: Pointer): Integer;
begin
  mi_free(P);
  Result := 0;
end;

function do_ReallocMem(P: Pointer; Size: NativeInt): Pointer;
begin
  Result := mi_realloc(P, Size);
end;

function do_AllocMem(Size: NativeInt): Pointer;
begin
  Result := mi_malloc(Size);
  if Result <> nil then
    Fast_FillByte(Result, Size, 0);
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
    GetMem: do_GetMem;
    FreeMem: do_FreeMem;
    ReallocMem: do_ReallocMem;
    AllocMem: do_AllocMem;
    RegisterExpectedMemoryLeak: do_RegisterExpectedMemoryLeak;
    UnregisterExpectedMemoryLeak: do_UnregisterExpectedMemoryLeak;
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

