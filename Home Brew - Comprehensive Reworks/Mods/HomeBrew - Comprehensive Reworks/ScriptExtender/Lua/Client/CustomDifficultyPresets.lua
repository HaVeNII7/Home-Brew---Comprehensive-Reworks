-- Native Custom Difficulty menu presets. All operations are user initiated.
local M={}
local Files=Ext.Require('Shared/PresetFiles.lua')
local L=Ext.Require('Shared/HB_UILocalization.lua')
-- Translate known shared preset-file errors without changing other preset consumers.
local function fileError(err)
    if type(err)~='string' then return err end
    local clean=err:gsub('^.-:%d+: ', '')
    local fixed={["Preset name must be text."]=true,["Preset name must be 1-64 characters and cannot contain slashes or control characters."]=true,["Automatic preset file discovery requires Script Extender v33 or newer."]=true,["Unsafe preset filename."]=true,["Preset exceeds size limit."]=true,["Preset cannot be safely serialized."]=true}
    if fixed[clean] then return L(clean) end
    for _,prefix in ipairs({"Too many preset files in ","Script Extender could not enumerate ","Cannot read preset ","Malformed JSON preset ","Could not write ","Could not verify "}) do
        if clean:sub(1,#prefix)==prefix then
            return L(prefix..'[1]',clean:sub(#prefix+1))
        end
    end
    return err
end
local DIR='HomeBrew/DifficultyPresets'
local SCHEMA='HB_CustomDifficultyPreset_V1'
local function read(o,k) local ok,v=pcall(function() return o[k] end); if ok then return v end end
local function primitive(v) if type(v)=='string' and v~='' then return v end end
local function guid(v)
    if v==nil then return nil end
    local s=tostring(v):lower()
    if s:match('^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$') then return s end
end
local function text(v)
    if type(v)=='string' then return v~='' and v or nil end
    local h=read(v,'Handle'); h=read(h,'Handle') or h
    if h then return tostring(h) end
    return primitive(read(v,'Str'))
end
local function localized(v)
    local t=text(v)
    if t and Ext.Loca and Ext.Loca.GetTranslatedString then
        local ok,x=pcall(Ext.Loca.GetTranslatedString,t,'')
        if ok and type(x)=='string' and x~='' then return x end
    end
    return t
end
local function catalog()
    local result={}
    local s=Ext.StaticData
    if not s then return result end
    local all,get=s.GetAll or s.GetAllGuidResources,s.Get or s.GetGuidResource
    if not all or not get then return result end
    local ok,ids=pcall(all,'RulesetModifier')
    if not ok or not ids then return result end
    local function add(k,id)
        if not k or k=='' then return end
        if result[k]==nil then result[k]=id elseif result[k]~=id then result[k]=false end
    end
    for _,id in ipairs(ids) do
        local found,r=pcall(get,id,'RulesetModifier')
        local g=guid(id)
        if found and r and g then
            add(text(read(r,'DisplayName')),g);add(localized(read(r,'DisplayName')),g)
            add(primitive(read(r,'Name')),g)
        end
    end
    return result
end
local function key(row,cat)
    local name=text(read(row,'Text'))
    for _,field in ipairs({'ModifierUUID','ModifierId','Modifier','RulesetModifier','UUID'}) do
        local v=read(row,field)
        local id=guid(v) or guid(read(v,'UUID')) or guid(read(v,'Id'))
        if id then return 'uuid:'..id end
    end
    local id=name and cat[name]
    if id then return 'uuid:'..id end
    -- Some native viewmodels expose only their localized text. Never use a
    -- row index as identity. Exact text+description fallback is language bound.
    if name then return 'text:'..name..'\n'..(text(read(row,'Description')) or '') end
end
local function optionKey(opt)
    for _,f in ipairs({'UUID','Id','Value','Name'}) do
        local v=read(opt,f)
        if type(v)=='string' and v~='' then return f..':'..v end
        if type(v)=='number' then return f..':'..tostring(v) end
        local t=text(v); if t then return f..':'..t end
    end
end
local function rowValue(row)
    local kind=tostring(read(row,'ListItemType') or '')
    if kind=='Slider' then
        local v=read(row,'Value'); if type(v)=='number' and v==v and math.abs(v)<math.huge then return 'number',v end
    elseif kind=='TickBox' then
        local v=read(row,'Value'); if type(v)=='boolean' then return 'boolean',v end
    else
        local options,selected=read(row,'Options'),read(row,'SelectedValue')
        if options and selected then
            local v=optionKey(selected)
            if v then return 'option',v end
        end
    end
end
local function snapshot(native,cat)
    local rows=read(native,'CustomSettings')
    assert(rows and #rows>0 and #rows<=1024,L("Native Custom Settings collection is unavailable."))
    local result,ordered={},{}
    for i=1,#rows do
        local row=rows[i]
        local k=key(row,cat)
        local kind,value=rowValue(row)
        assert(k and kind,L("Cannot identify or read setting [1] ([2]).",i,tostring(text(read(row,'Text')))))
        assert(not result[k],L("Ambiguous native setting identity: [1]",k))
        result[k]={row=row,kind=kind,value=value}
        ordered[#ordered+1]=k
    end
    return result,ordered
end
local function equal(a,b)
    if type(a)=='number' and type(b)=='number' then return math.abs(a-b)<0.0001 end
    return a==b
end
local function candidate(row,kind,value)
    if kind=='number' then
        local lo,hi,step=read(row,'Min'),read(row,'Max'),read(row,'Step')
        if type(value)~='number' or value~=value or type(lo)~='number' or type(hi)~='number' or value<lo-0.0001 or value>hi+0.0001 then return nil end
        if type(step)=='number' and step>0 then
            local n=(value-lo)/step
            if math.abs(n-math.floor(n+0.5))>0.001 then return nil end
        end
        return value
    elseif kind=='boolean' then if type(value)=='boolean' then return value end
    elseif kind=='option' and type(value)=='string' then
        local opts=read(row,'Options'); if not opts then return nil end
        local match
        for i=1,#opts do
            if optionKey(opts[i])==value then if match then return nil end;match=opts[i] end
        end
        return match
    end
end
local function allowed(native,row)
    return read(native,'IsMainMenu')==true or read(row,'EditableInGame')==true
end
local function validView(view)
    local n=view.Native
    return n and read(n,'IsInCustomMode')==true and (read(n,'IsMainMenu')==true or read(n,'IsHost')==true)
end
-- On-demand trace only, never a recurring console message.
local trace={}
local function note(...)
    local a={};for i=1,select('#',...) do a[i]=tostring(select(i,...)) end
    trace[#trace+1]=table.concat(a,' | ')
end
local function saveTrace()
    if Ext.IO and Ext.IO.SaveFile then
        pcall(Ext.IO.SaveFile,'HomeBrew/Diagnostics/HB_CustomDifficultyPreset_Diagnostics.txt',table.concat(trace,'\n'))
    end
end
local function label(row,k) return text(read(row,'Text')) or k end
-- Resolve the current native menu at every asynchronous boundary.
local function write(getNative,k,kind,value,cat,pause)
    local function liveRow()
        local native=getNative();local rows=snapshot(native,cat);local r=rows[k]
        assert(r and r.kind==kind and allowed(native,r.row),L("Setting unavailable: [1]",k))
        return native,r
    end
    local native,r=liveRow();local name=label(r.row,k)
    local v=candidate(r.row,kind,value);assert(v~=nil,L("Invalid preset value: [1]",name))
    note('WRITE',name,k,kind,'before',r.value,'requested',value)
    if kind=='option' then r.row.SelectedValue=v else r.row.Value=v end
    local _,direct=rowValue(r.row);note('AFTER_ASSIGN',direct)
    -- The setter may enqueue a native UI update. Do not retry or roll back
    -- merely because the replacement row still shows its previous value.
    native,r=liveRow()
    if not equal(r.value,value) then
        native,r=nil,nil
        for _,delay in ipairs({50,100,200,400}) do
            pause(delay);native,r=liveRow();note('ASSIGN_SETTLED',delay,r.value)
            if equal(r.value,value) then break end
            native,r=nil,nil
        end
        if not r then native,r=liveRow() end
    end
    assert(equal(r.value,value),L("Could not stage [1] (requested [2], actual [3]).",name,tostring(value),tostring(r.value)))
    local command=read(native,'ValueChanged');assert(command,L("Native ValueChanged command unavailable."))
    command:Execute(r.row)
    native,r,command,v=nil,nil,nil,nil
    -- Allow the native command to finish before checking the result or
    -- starting another setting. Never retain a row across this boundary.
    for _,delay in ipairs({50,100,200,400}) do
        pause(delay);native,r=liveRow();note('COMMAND_SETTLED',delay,r.value)
        if equal(r.value,value) then return end
        native,r=nil,nil
    end
    native,r=liveRow()
    error(L("Could not apply [1] (requested [2], actual [3]).",name,tostring(value),tostring(r.value)),0)
end
local function load(native,preset,cat,pause)
    local getNative=type(native)=='function' and native or function() return native end
    pause=pause or function() end
    trace={};note('HB_DIFFICULTY_PRESET_V3','mainMenu',read(getNative(),'IsMainMenu'))
    assert(preset.Schema==SCHEMA and type(preset.Settings)=='table',L("Not a HomeBrew difficulty preset."))
    local current,order=snapshot(getNative(),cat)
    local plan,skipped={},0
    for _,k in ipairs(order) do
        local r=current[k]; local entry=preset.Settings[k]
        if entry==nil then skipped=skipped+1
        elseif type(entry)~='table' or entry.Kind~=r.kind then error(L("Incompatible setting: [1]",k))
        elseif not allowed(getNative(),r.row) then if not equal(r.value,entry.Value) then skipped=skipped+1 end
        else
            assert(candidate(r.row,r.kind,entry.Value)~=nil,L("Invalid preset value: [1]",k))
            plan[#plan+1]={key=k,kind=r.kind,before=r.value,after=entry.Value}
        end
    end
    for _,r in pairs(current) do r.row=nil end
    local count=0
    local ok,err=pcall(function()
        for _,p in ipairs(plan) do
            local live=snapshot(getNative(),cat);local r=live[p.key]
            assert(r and r.kind==p.kind and allowed(getNative(),r.row),L("Setting became unavailable: [1]",p.key))
            if not equal(r.value,p.after) then write(getNative,p.key,p.kind,p.after,cat,pause);count=count+1 end
        end
        pause(100)
        local final=snapshot(getNative(),cat)
        for _,p in ipairs(plan) do assert(final[p.key] and equal(final[p.key].value,p.after),L("Final verification failed: [1]",p.key)) end
    end)
    if not ok then
        note('FAIL',err)
        -- A ruleset selection can reset other rows; restore the entire original
        -- editable snapshot in native order, then verify it independently.
        local restored=true
        for _,k in ipairs(order) do
            local before=current[k]
            local back=pcall(function()
                local live=snapshot(getNative(),cat);local r=live[k]
                assert(r and r.kind==before.kind,L("Cannot restore setting"))
                if not equal(r.value,before.value) then
                    assert(allowed(getNative(),r.row),L("Cannot restore locked setting"))
                    write(getNative,k,before.kind,before.value,cat,pause)
                end
            end)
            restored=restored and back
        end
        local verified=pcall(function()
            pause(100)
            local final=snapshot(getNative(),cat)
            for _,k in ipairs(order) do assert(final[k] and equal(final[k].value,current[k].value)) end
        end)
        restored=restored and verified
        note('ROLLBACK',restored);saveTrace()
        local clean=tostring(err):gsub('^.-:%d+: ','')
        error(clean..(restored and (' '..L("Changes restored.")) or (' '..L("Cancel the menu to discard incomplete changes."))),0)
    end
    note('SUCCESS',count,skipped);saveTrace()
    return count,skipped
end
function M.Fields()
    local f={}
    for _,name in ipairs({'Open','SaveMode','LoadMode'}) do f['HB_DP'..name]={Type='Bool',Notify=true} end
    for _,name in ipairs({'Name','Status','Title','SaveLabel','LoadLabel'}) do f['HB_DP'..name]={Type='String',Notify=true} end
    f.HB_DPIndex={Type='Int32',Notify=true};f.HB_DPRows={Type='Collection'}
    for _,name in ipairs({'OpenSave','OpenLoad','Save','Load','Cancel'}) do f['HB_DP'..name]={Type='Command'} end
    return f
end
local function refresh(vm,state)
    local names,err=Files.Discover(DIR);assert(names,fileError(err))
    for i=#vm.HB_DPRows,1,-1 do vm.HB_DPRows[i]=nil end
    state.files={}
    for _,file in ipairs(names) do
        local data=Files.Read(DIR,file)
        if data and data.Schema==SCHEMA and type(data.Name)=='string' and not data.Deleted and type(data.Settings)=='table' then
            local row=Ext.UI.Instantiate('HB_DifficultyPresetRow_v1');row.Name=data.Name
            vm.HB_DPRows[#vm.HB_DPRows+1]=row;state.files[#state.files+1]=file
        end
    end
    vm.HB_DPIndex=#state.files>0 and 0 or -1
end
function M.RegisterRow() Ext.UI.RegisterType('HB_DifficultyPresetRow_v1',{Name={Type='String'}}) end
function M.Bind(vm,dispatch,loc)
    local state={}
    vm.HB_DPOpen=false;vm.HB_DPSaveMode=false;vm.HB_DPLoadMode=false;vm.HB_DPName='';vm.HB_DPStatus='';vm.HB_DPTitle='';vm.HB_DPIndex=-1
    vm.HB_DPSaveLabel=loc('Save Preset');vm.HB_DPLoadLabel=loc('Load Preset')
    local function bind(action,fn)
        vm['HB_DP'..action]:SetHandler(function()
            dispatch(function(view)
                local live=view.Browser
                if state.busy then return end
                local ok,err=pcall(function()
                    assert(validView(view),L("Open the native Custom Difficulty menu as host first."))
                    fn(live,view.Native)
                end)
                if not ok then
                    local message=tostring(err):gsub('^.-:%d+: ','')
                    live.HB_DPStatus=message;live.HB_DPOpen=true
                end
            end)
        end)
    end
    bind('OpenSave',function(v) v.HB_DPTitle=v.HB_DPSaveLabel;v.HB_DPSaveMode=true;v.HB_DPLoadMode=false;v.HB_DPName='';v.HB_DPStatus='';v.HB_DPOpen=true end)
    bind('OpenLoad',function(v) v.HB_DPTitle=v.HB_DPLoadLabel;v.HB_DPSaveMode=false;v.HB_DPLoadMode=false;v.HB_DPStatus='';v.HB_DPOpen=true;refresh(v,state);v.HB_DPLoadMode=true;if #state.files==0 then v.HB_DPStatus=L("No saved difficulty presets.") end end)
    bind('Cancel',function(v) v.HB_DPOpen=false end)
    bind('Save',function(v,native)
        assert(v.HB_DPOpen and v.HB_DPSaveMode,L("Save dialog is closed."))
        local valid,name=pcall(Files.CleanName,v.HB_DPName)
        if not valid then error(fileError(name),0) end
        local filename=Files.FileFor(name,'difficulty')
        assert(not Ext.IO.LoadFile(DIR..'/'..filename),L("A preset with this filename already exists. Choose another name."))
        local rows,order=snapshot(native,catalog());local settings={}
        for _,k in ipairs(order) do settings[k]={Kind=rows[k].kind,Value=rows[k].value} end
        local ok,err=Files.Write(DIR,filename,{Schema=SCHEMA,Name=name,Settings=settings});assert(ok,fileError(err))
        v.HB_DPOpen=false
    end)
    bind('Load',function(v,native)
        assert(v.HB_DPOpen and v.HB_DPLoadMode,L("Load dialog is closed."))
        local file=state.files and state.files[v.HB_DPIndex+1];assert(file,L("Select a saved preset."))
        local data,err=Files.Read(DIR,file);assert(data,fileError(err))
        assert(Ext.Timer and Ext.Timer.WaitFor,L("Native UI scheduling is unavailable."))
        local cat=catalog()
        local activeNative=native
        local co=coroutine.create(function()
            return load(function() return activeNative end,data,cat,coroutine.yield)
        end)
        state.busy=true
        v.HB_DPStatus=L("Applying preset...")
        local function advance(view)
            local browser=view.Browser
            if not validView(view) or not read(browser,'HB_DPOpen') then
                state.busy=false;return
            end
            activeNative=view.Native
            local ok,a,b=coroutine.resume(co)
            activeNative=nil
            if not ok or coroutine.status(co)=='dead' then
                state.busy=false
                if not ok then
                    note('TRANSACTION_ERROR',a);saveTrace()
                    browser.HB_DPStatus=tostring(a):gsub('^.-:%d+: ','')
                    return
                end
                browser.HB_DPStatus=L("Applied [1] settings. [2] unavailable or locked settings left unchanged. Confirm in the native menu to commit.",a,b)
                browser.HB_DPLoadMode=false;browser.HB_DPSaveMode=false
                if b==0 then browser.HB_DPOpen=false end
                return
            end
            -- One-shot continuation only during an explicit preset load.
            Ext.Timer.WaitFor(a,function() dispatch(advance) end)
        end
        advance({Browser=v,Native=native})
    end)
end
M.Snapshot=snapshot;M.Load=load
return M
