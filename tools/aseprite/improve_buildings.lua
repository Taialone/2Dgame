-- Rebuild the existing building cells in Aseprite; all other pixels are preserved.
-- From the project root: tools/aseprite/aseprite.exe --batch --script tools/aseprite/improve_buildings.lua
-- The PNGs are runtime exports. Layered *_gritty.aseprite sources keep materials
-- editable; the original .aseprite source files remain available for comparison.
local root = app.params.root or "."
local pc = app.pixelColor
local function rgb(r, g, b, a) return pc.rgba(r, g, b, a or 255) end
local function hex(s)
  return rgb(tonumber(s:sub(1,2),16), tonumber(s:sub(3,4),16), tonumber(s:sub(5,6),16))
end
local function pixel(im, x, y, c)
  if x >= 0 and x < im.width and y >= 0 and y < im.height then im:drawPixel(x,y,c) end
end
local function clear(im, x0, y0, w, h)
  for y=y0,y0+h-1 do for x=x0,x0+w-1 do im:drawPixel(x,y,0) end end
end
local function shade(c, amount)
  return rgb(math.max(0,math.min(255,pc.rgbaR(c)+amount)),
    math.max(0,math.min(255,pc.rgbaG(c)+amount)),
    math.max(0,math.min(255,pc.rgbaB(c)+amount)))
end
-- Source material was generated against the actual survivor sheet, then projected
-- here to the existing pixel grid. No runtime texture resampling is introduced.
local reference=Image{fromFile=root.."/tools/art_sources/building_materials_master.png"}
assert(reference, "Missing architectural material source")
local halfw,halfh=math.floor(reference.width/2),math.floor(reference.height/2)
local function sample(kind,u,v,light)
  local r,g,b=0,0,0
  -- Small area filter at export time keeps plaster clusters without single-pixel glitter.
  for dy=-1,1 do for dx=-1,1 do
    local xx=math.floor(math.max(0,math.min(0.999,u+dx/128))*halfw)
    local yy=math.floor(math.max(0,math.min(0.999,v+dy/128))*halfh)
    local c=reference:getPixel((kind%2)*halfw+xx,math.floor(kind/2)*halfh+yy)
    r=r+pc.rgbaR(c); g=g+pc.rgbaG(c); b=b+pc.rgbaB(c)
  end end
  local function q(n) return math.max(0,math.min(255,math.floor(n*light/9/3+0.5)*3)) end
  return rgb(q(r),q(g),q(b))
end
local function face_y(x,top)
  return top+16+math.floor((x<32 and x or 63-x)/2)
end
local function diamond(im,ox,oy,top,kind)
  for x=0,63 do
    local upper=top+15-math.floor((x<32 and x or 63-x)/2)
    for y=upper,face_y(x,top) do
      local dx,dy=(x-31.5)/32,(y-top-15.5)/16
      local u,v=(dx+dy+1)/2,(dy-dx+1)/2
      -- Keep corrugations parallel across tile boundaries; reflect only along their length.
      if kind==3 then v=1-math.abs(v*2-1) end
      -- Sample an even patch for wall caps; the broad source lighting must not repeat per metre.
      if kind==0 then u=0.42+u*0.12; v=0.22+v*0.10 end
      pixel(im,ox+x,oy+y,sample(kind,u,v,kind==3 and 0.93 or 0.92))
    end
  end
end
local function wall(material,detail,ox,oy,mode)
  local top=14
  for x=0,63 do
    local left=x<32
    local u=(left and x or 63-x)/31
    local sy=face_y(x,top)
    for j=0,33 do
      local c=sample(mode==0 and 0 or 2,u,j/33,left and 0.99 or 0.73)
      if j<2 then c=shade(c,-10) end
      if j>31 then c=shade(c,-12) end
      pixel(material,ox+x,oy+sy+j,c)
    end
  end
  diamond(material,ox,oy,top,0)
  if mode==2 then
    for _,left in ipairs({true,false}) do
      for u=9,23 do
        local x=left and u or 63-u
        for v=5,33 do pixel(material,ox+x,oy+face_y(x,top)+v,0) end
        pixel(detail,ox+x,oy+face_y(x,top)+33,hex("5c5549"))
      end
    end
  end
end
local function facade(material,detail,ox,levels,style)
  local top=224-levels*34
  for x=0,63 do
    local left=x<32
    local u=(left and x or 63-x)/31
    local sy=face_y(x,top)
    for j=0,levels*34-1 do
      local v=j%34
      local c=sample(1,u,v/33,left and 1.02 or 0.74)
      if style==1 then c=shade(c,-5) end
      -- Thin floor slab/eave with contact shadow gives each storey depth.
      if v==0 then c=hex(left and "4c4439" or "34342e") end
      if v==32 then c=hex(left and "a09379" or "736e5c") end
      if v==33 then c=hex(left and "5c5547" or "414239") end
      pixel(material,ox+x,sy+j,c)
    end
  end
  diamond(material,ox,0,top,3)
end
local function export(name, w,h, paint, touched)
  local path=root.."/assets/pixel/tiles/"..name..".png"
  local s=app.open(path)
  assert(s and s.width==w and s.height==h, name.." has unexpected size")
  local before=Image(w,h,ColorMode.RGB)
  before:drawSprite(s,1)
  local base=Image(before)
  local material=Image(w,h,ColorMode.RGB)
  local detail=Image(w,h,ColorMode.RGB)
  paint(base,material,detail)
  local original=s.layers[1]
  original.name="Input reference (hidden)"
  original.isVisible=false
  local unchanged=s:newLayer(); unchanged.name="Unchanged terrain and vegetation"
  s:newCel(unchanged,1,base)
  local body=s:newLayer(); body.name="Plaster, concrete and continuous roofs"
  s:newCel(body,1,material)
  local trim=s:newLayer(); trim.name="Recessed glazing, doors and weathering"
  s:newCel(trim,1,detail)
  local after=Image(w,h,ColorMode.RGB)
  after:drawSprite(s,1)
  local changed=0
  for y=0,h-1 do for x=0,w-1 do
    if before:getPixel(x,y) ~= after:getPixel(x,y) then
      assert(touched(x,y), name..": edit escaped the intended cells")
      changed=changed+1
    end
  end end
  -- A second run is intentionally pixel-identical.
  assert(s:saveAs(root.."/tools/aseprite_sources/"..name.."_gritty.aseprite"))
  assert(after:saveAs(path))
  print(name..": "..w.."x"..h..", "..changed.." changed pixels; unrelated cells preserved")
  s:close()
end
export("world_iso_atlas",640,160,function(base,material,detail)
  clear(base,0,80,192,80)
  clear(base,256,80,64,80)
  for mode=0,2 do wall(material,detail,mode*64,80,mode) end
  diamond(material,256,80,16,3)
end,function(x,y) return y>=80 and (x<192 or (x>=256 and x<320)) end)
export("world_scenery",384,256,function(base,material,detail)
  clear(base,0,0,256,256)
  for slot=0,3 do facade(material,detail,slot*64,slot+2,slot%2) end
end,function(x,y) return x<256 end)
