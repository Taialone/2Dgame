-- Normalize generated reference sheets in Aseprite; preserve the runtime 64x88 / foot-y=80 contract.
-- Run from project root: tools/aseprite/aseprite.exe --batch --script tools/aseprite/import_gritty_actors.lua
local root = app.params.root or app.fs.currentPath
local pc = app.pixelColor
local function path(p) return app.fs.joinPath(root, p) end
local directions = {"front", "back", "side"}
local states = {"idle", "walk_0", "walk_1"}
local colors = {{1,1,1}, {0.78,1.04,1.28}, {1.24,0.91,0.76},
                {1.13,0.79,0.91}, {0.76,1.05,0.88}, {1.16,1.10,0.96}}
local function channel(n) return math.max(0, math.min(255, math.floor(n / 4 + 0.5) * 4)) end

local function bounds(img, x0, y0, w, h)
  local left, top, right, bottom = x0+w, y0+h, x0-1, y0-1
  for y=y0,y0+h-1 do for x=x0,x0+w-1 do
    if pc.rgbaA(img:getPixel(x,y)) >= 180 then
      left=math.min(left,x); top=math.min(top,y)
      right=math.max(right,x); bottom=math.max(bottom,y)
    end
  end end
  assert(right>left and bottom>top, "Empty reference frame")
  return {left=left, top=top, right=right, bottom=bottom}
end

local function normalized(src, b, scale, variant, zombie)
  local out = Image(64,88,ColorMode.RGB)
  -- Contact shadow is kept separate in the editable document below.
  local center = (b.left+b.right)*0.5
  local opaque = 0
  for y=0,79 do for x=0,63 do
    local sx=math.floor(center + (x-31.5)/scale)
    local sy=math.floor(b.bottom + (y-79)/scale)
    if sx>=b.left and sx<=b.right and sy>=b.top and sy<=b.bottom then
      local p=src:getPixel(sx,sy)
      if pc.rgbaA(p)>=140 then
        local r,g,blue=pc.rgbaR(p),pc.rgbaG(p),pc.rgbaB(p)
        -- Restrict palette changes to cloth: head, hands and boots retain their materials.
        local cloth = y>=22 and y<=51 and (zombie or (g>blue*1.16 and r<g*1.24 and g>36))
        if cloth then
          local c=colors[variant+1]
          r=r*c[1]; g=g*c[2]; blue=blue*c[3]
        end
        out:drawPixel(x,y,pc.rgba(channel(r*1.12),channel(g*1.12),channel(blue*1.12),255))
        opaque=opaque+1
      end
    end
  end end
  assert(opaque>500 and opaque<3000, "Bad actor silhouette / transparency")
  return out
end

local shadow=Image(64,88,ColorMode.RGB)
for y=77,83 do for x=20,43 do
  if ((x-31.5)/12)^2+((y-80)/3.5)^2<=1 then
    shadow:drawPixel(x,y,pc.rgba(12,17,18,95))
  end
end end

local function export_set(source, columns, variants, zombie)
  local src=Image{fromFile=path("tools/art_sources/"..source)}
  assert(src, "Missing reference sheet "..source)
  local cw,ch=math.floor(src.width/columns),math.floor(src.height/3)
  local boxes,maxheight,maxwidth={},0,0
  for row=0,2 do for col=0,columns-1 do
    local b=bounds(src,col*cw,row*ch,cw,ch)
    boxes[#boxes+1]=b
    maxheight=math.max(maxheight,b.bottom-b.top+1)
    maxwidth=math.max(maxwidth,b.right-b.left+1)
  end end
  local scale=math.min(72/maxheight,44/maxwidth)
  local sheet=Image(64*columns*variants,88*3,ColorMode.RGB)
  local exported=0
  for variant=0,variants-1 do
    local sprite=Sprite(64,88,ColorMode.RGB)
    local body=sprite.layers[1]; body.name="Clothing and silhouette"
    local contact=sprite:newLayer(); contact.name="Contact shadow"; contact.stackIndex=1
    for row=0,2 do for col=0,columns-1 do
      local index=row*columns+col+1
      if index>1 then sprite:newEmptyFrame() end
      sprite.frames[index].duration=zombie and 0.20 or 0.125
      local img=normalized(src,boxes[index],scale,variant,zombie)
      sprite:newCel(contact,index,shadow,Point(0,0))
      sprite:newCel(body,index,img,Point(0,0))
      local merged=Image(shadow); merged:drawImage(img)
      local name
      if zombie then
        name=string.format("zombie_%d_%s_%d.png",variant,directions[row+1],col)
      else
        name=string.format("player_v%d_%s_%s.png",variant,directions[row+1],states[col+1])
        if variant==0 then
          merged:saveAs(path("assets/pixel/actors/player_"..directions[row+1].."_"..states[col+1]..".png"))
          exported=exported+1
        end
      end
      assert(merged.width==64 and merged.height==88)
      merged:saveAs(path("assets/pixel/actors/"..name))
      sheet:drawImage(merged,Point((variant*columns+col)*64,row*88))
      exported=exported+1
    end end
    for row=0,2 do
      if zombie then
        local tag=sprite:newTag(row*columns+1,row*columns+columns)
        tag.name=directions[row+1].."_walk"
      else
        local idle=sprite:newTag(row*columns+1,row*columns+1)
        idle.name=directions[row+1].."_idle"
        local walk=sprite:newTag(row*columns+2,row*columns+3)
        walk.name=directions[row+1].."_walk"
      end
    end
    sprite:saveAs(path(string.format("tools/aseprite_sources/%s_gritty_v%d.aseprite",zombie and "zombies" or "survivors",variant)))
    sprite:close()
  end
  local name=zombie and "zombies" or "survivors"
  sheet:saveAs(path("previews/"..name.."-gritty-sheet.png"))
  print(string.format("PASS: %s %d PNGs, 64x88, aligned foot baseline; source %dx%d",name,exported,src.width,src.height))
end

export_set("survivor_gritty_master.png",3,6,false)
export_set("zombie_gritty_master.png",2,3,true)
