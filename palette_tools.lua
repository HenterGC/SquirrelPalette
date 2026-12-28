-- Local filter. Never writes input history.
local M = {}
function M.init(env)
  local cfg = env.engine.schema.config
  env.cc = Opencc("t2s.json")
  env.limit = cfg:get_int("palette4/limit") or 6
  env.hidden,env.lower = {},{}
  for word in (cfg:get_string("palette4/hide") or ""):gmatch("%S+") do env.hidden[word]=true end
  for word in (cfg:get_string("palette4/lower") or ""):gmatch("%S+") do env.lower[word]=true end
end
function M.func(input,env)
  local later,n,k={},0,0
  for cand in input:iter() do
    local c=cand
    local prediction=c.type=="prediction"
    if prediction and env.cc and not env.engine.context:get_option("traditionalization") then
      c=ShadowCandidate(c,c.type,env.cc:convert(c.text),"")
    end
    if not env.hidden[c.text] then
      if env.lower[c.text] and n<3 then table.insert(later,c)
      else
        yield(c)
        n=n+1
        if n==3 then
          for _,v in ipairs(later) do if not prediction or n<env.limit then yield(v); n=n+1 end end
          later={}
        end
        if prediction and n>=env.limit then return end
      end
    end
    k=k+1
    if k>=80 and n==0 then break end
  end
  for _,v in ipairs(later) do if v.type~="prediction" or n<env.limit then yield(v);n=n+1 end end
end
return M
